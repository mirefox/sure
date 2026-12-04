require "test_helper"

class CreditCardStatementMonthsControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    sign_in users(:family_admin)
    @account = accounts(:credit_card)
    @account.entries.destroy_all
    @account.accountable.update!(statement_close_day: 28)
  end

  test "lists the statement periods on the card's tab" do
    create_transaction(account: @account, date: Date.current - 40, amount: 25, name: "Older coffee")

    get account_path(@account, tab: "monthly")

    assert_response :success
    assert_select "[data-testid=statement-month]", minimum: 2
  end

  test "shows every item of a period" do
    entry = create_transaction(account: @account, date: Date.current, amount: 25, name: "Corner shop")
    period = CreditCard::StatementPeriods.new(@account).all.find { |candidate| candidate.range.cover?(entry.date) }

    get account_statement_month_path(@account, period.key)

    assert_response :success
    assert_select "[data-testid=statement-month-entry]", text: /Corner shop/
  end

  test "refuses a date that ends no period" do
    create_transaction(account: @account, date: Date.current, amount: 25)

    get account_statement_month_path(@account, "1999-01-01")

    assert_response :not_found
  end

  test "refuses an account that is not a credit card" do
    get account_statement_month_path(accounts(:depository), Date.current.iso8601)

    assert_response :not_found
  end
end
