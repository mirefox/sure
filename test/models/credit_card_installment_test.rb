require "test_helper"

class CreditCardInstallmentTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:credit_card)
  end

  test "anchors on the first statement from the installment a statement shows" do
    plan = @account.credit_card_installments.create!(
      name: "Phone", installment_amount: 950.83, installment_count: 6,
      statement_on: Date.new(2026, 11, 29), statement_number: 5
    )

    assert_equal Date.new(2026, 7, 29), plan.first_billing_on
    assert_equal Date.new(2026, 12, 29), plan.last_billing_on
  end

  test "counts what is still to come on a date" do
    plan = build_plan(installment_amount: 766.66, installment_count: 6, statement_on: Date.new(2026, 11, 29), statement_number: 3)
    as_of = Date.new(2026, 12, 4)

    assert_equal 3, plan.billed_count(as_of: as_of)
    assert_equal 3, plan.remaining_count(as_of: as_of)
    assert_equal BigDecimal("2299.98"), plan.remaining_amount(as_of: as_of)
    assert_equal Date.new(2026, 12, 29), plan.next_billing_on(as_of: as_of)
  end

  test "an installment counts as billed on its statement date" do
    plan = build_plan(installment_count: 2, statement_on: Date.new(2026, 11, 29), statement_number: 1)

    assert_equal 1, plan.billed_count(as_of: Date.new(2026, 11, 29))
    assert_equal 0, plan.billed_count(as_of: Date.new(2026, 11, 28))
  end

  test "keeps a month-end anchor on month ends" do
    plan = build_plan(installment_count: 3, statement_on: Date.new(2027, 1, 31), statement_number: 1)

    assert_equal [ Date.new(2027, 1, 31), Date.new(2027, 2, 28), Date.new(2027, 3, 31) ], plan.billing_dates
  end

  test "bills a different last installment when one is set" do
    plan = build_plan(installment_amount: 100, last_installment_amount: 90, installment_count: 3,
                      statement_on: Date.new(2026, 11, 29), statement_number: 2)

    assert_equal BigDecimal("90"), plan.remaining_amount(as_of: Date.new(2026, 12, 4))
    assert_equal BigDecimal("290"), plan.total_amount
  end

  test "a deferred payment is one installment on a later statement" do
    plan = build_plan(installment_amount: 3000.25, installment_count: 1, statement_on: Date.new(2027, 2, 28), statement_number: 1)

    assert_equal 1, plan.remaining_count(as_of: Date.new(2026, 12, 4))
    assert plan.completed?(as_of: Date.new(2027, 2, 28))
  end

  test "rejects an installment number past the plan's count" do
    plan = build_plan(installment_count: 3, statement_number: 4)

    assert_not plan.valid?
    assert plan.errors.of_kind?(:statement_number, :less_than_or_equal_to)
  end

  test "rejects a non-positive amount" do
    plan = build_plan(installment_amount: 0)

    assert_not plan.valid?
    assert plan.errors.of_kind?(:installment_amount, :greater_than)
  end

  test "belongs only to a credit card" do
    plan = accounts(:depository).credit_card_installments.new(
      name: "Wrong", installment_amount: 10, installment_count: 2, statement_on: Date.current, statement_number: 1
    )

    assert_not plan.valid?
    assert plan.errors.of_kind?(:account, :invalid)
  end

  test "the forecast totals open plans and groups them by statement month" do
    @account.credit_card_installments.create!(name: "A", installment_amount: 100, installment_count: 3,
                                              statement_on: Date.new(2026, 11, 29), statement_number: 1)
    @account.credit_card_installments.create!(name: "B", installment_amount: 50, installment_count: 1,
                                              statement_on: Date.new(2027, 1, 29), statement_number: 1)
    @account.credit_card_installments.create!(name: "Done", installment_amount: 999, installment_count: 1,
                                              statement_on: Date.new(2026, 10, 29), statement_number: 1)

    forecast = CreditCard::InstallmentForecast.new(@account, as_of: Date.new(2026, 12, 4))

    assert_equal [ "A", "B" ], forecast.open_plans.map(&:name)
    assert_equal Money.new(250, @account.currency), forecast.remaining_total
    assert_equal Money.new(1250, @account.currency), forecast.total_commitment
    assert_equal [ Date.new(2026, 12, 1), Date.new(2027, 1, 1) ], forecast.months.map(&:month)
    assert_equal [ Money.new(100, @account.currency), Money.new(150, @account.currency) ], forecast.months.map(&:amount)
  end

  private
    def build_plan(**attrs)
      @account.credit_card_installments.new({
        name: "Plan", installment_amount: 100, installment_count: 3,
        statement_on: Date.new(2026, 11, 29), statement_number: 1
      }.merge(attrs)).tap(&:valid?)
    end
end
