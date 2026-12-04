require "test_helper"

class CreditCard::StatementPeriodsTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @account = accounts(:credit_card)
    @account.entries.destroy_all
    @account.accountable.update!(statement_close_day: 29)
    @today = Date.new(2026, 12, 4)
  end

  test "splits a card's history into periods ending on the close day, newest first" do
    create_transaction(account: @account, date: Date.new(2026, 11, 2), amount: 10)
    create_transaction(account: @account, date: Date.new(2026, 10, 15), amount: 10)

    periods = CreditCard::StatementPeriods.new(@account, today: @today).all

    assert_equal [ Date.new(2026, 12, 29), Date.new(2026, 11, 29), Date.new(2026, 10, 29) ], periods.map(&:end_on)
    assert_equal Date.new(2026, 10, 30), periods.second.start_on
    assert periods.first.open?(@today)
  end

  test "an uploaded statement's own dates win for its period and the one before" do
    create_transaction(account: @account, date: Date.new(2026, 10, 29), amount: 10)
    create_transaction(account: @account, date: Date.new(2026, 11, 20), amount: 10)
    statement = create_statement(start_on: Date.new(2026, 10, 29), end_on: Date.new(2026, 11, 28))

    periods = CreditCard::StatementPeriods.new(@account, today: @today).all
    november = periods.find { |period| period.statement == statement }

    assert_equal Date.new(2026, 10, 29)..Date.new(2026, 11, 28), november.range
    assert_equal Date.new(2026, 11, 29), periods.first.start_on
    assert_not periods.any? { |period| period.end_on == Date.new(2026, 10, 29) }, "the emptied October period is dropped"
  end

  test "leaves out closed periods with nothing in them" do
    create_transaction(account: @account, date: Date.new(2026, 8, 10), amount: 10)

    ends = CreditCard::StatementPeriods.new(@account, today: @today).all.map(&:end_on)

    assert_equal [ Date.new(2026, 12, 29), Date.new(2026, 8, 29) ], ends
  end

  test "falls back to calendar months without a close day" do
    @account.accountable.update!(statement_close_day: nil)
    create_transaction(account: @account, date: Date.new(2026, 11, 2), amount: 10)

    assert_equal [ Date.new(2026, 12, 31), Date.new(2026, 11, 30) ],
                 CreditCard::StatementPeriods.new(@account, today: @today).all.map(&:end_on)
  end

  test "finds a period by its key" do
    create_transaction(account: @account, date: Date.new(2026, 11, 2), amount: 10)
    periods = CreditCard::StatementPeriods.new(@account, today: @today)

    assert_equal Date.new(2026, 11, 29), periods.find("2026-11-29").end_on
    assert_nil periods.find("2026-11-15")
    assert_nil periods.find("not-a-date")
  end

  test "a month sums spending, refunds and payments and groups spending by top category" do
    parent = @account.family.categories.create!(name: "Living", color: "#123456")
    child = @account.family.categories.create!(name: "Groceries", color: "#123456", parent: parent)
    create_transaction(account: @account, date: Date.new(2026, 11, 2), amount: 100, category: child)
    create_transaction(account: @account, date: Date.new(2026, 11, 3), amount: -20, category: child)
    create_transaction(account: @account, date: Date.new(2026, 11, 4), amount: 50)
    create_transaction(account: @account, date: Date.new(2026, 11, 9), amount: -300, kind: "cc_payment")

    period = CreditCard::StatementPeriods.new(@account, today: @today).find("2026-11-29")
    month = CreditCard::StatementMonth.new(@account, period)

    assert_equal 4, month.entries.size
    assert_equal Money.new(150, @account.currency), month.spending
    assert_equal Money.new(20, @account.currency), month.refunds
    assert_equal Money.new(300, @account.currency), month.payments
    assert_equal Money.new(130, @account.currency), month.net_spending
    assert_equal [ [ "Living", 80 ], [ I18n.t("credit_cards.statement_months.uncategorized"), 50 ] ],
                 month.category_totals.map { |total| [ total.name, total.amount.amount.to_i ] }
  end

  test "a month takes its balances from the uploaded statement" do
    create_transaction(account: @account, date: Date.new(2026, 11, 2), amount: 10)
    create_statement(start_on: Date.new(2026, 10, 30), end_on: Date.new(2026, 11, 29), opening: 500, closing: 510)

    period = CreditCard::StatementPeriods.new(@account, today: @today).find("2026-11-29")
    month = CreditCard::StatementMonth.new(@account, period)

    assert_equal Money.new(500, @account.currency), month.opening_balance
    assert_equal Money.new(510, @account.currency), month.closing_balance
  end

  private
    def create_statement(start_on:, end_on:, opening: nil, closing: nil)
      statement = AccountStatement.create_from_upload!(
        family: @account.family,
        account: @account,
        file: Rack::Test::UploadedFile.new(
          StringIO.new("date,description,amount\n#{end_on},Coffee,5.00\n"),
          "text/csv",
          original_filename: "card_#{end_on}.csv"
        )
      )
      statement.update!(period_start_on: start_on, period_end_on: end_on, opening_balance: opening, closing_balance: closing)
      statement
    end
end
