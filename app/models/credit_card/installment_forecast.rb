# What a card's open installment plans still add to coming statements, read
# on one reference date.
class CreditCard::InstallmentForecast
  Month = Data.define(:month, :amount)

  attr_reader :account, :as_of

  def initialize(account, as_of: Date.current)
    @account = account
    @as_of = as_of
  end

  def plans
    @plans ||= account.credit_card_installments.ordered.to_a
  end

  def open_plans
    plans.reject { |plan| plan.completed?(as_of: as_of) }
  end

  def finished_plans
    plans.select { |plan| plan.completed?(as_of: as_of) }
  end

  def remaining_total
    money(open_plans.sum(BigDecimal("0")) { |plan| plan.remaining_amount(as_of: as_of) })
  end

  # The card's debt today plus everything already committed to later
  # statements: what the card owes once every plan has run out.
  def total_commitment
    money(account.balance.to_d + remaining_total.amount)
  end

  # One row per calendar month with something to bill, earliest first.
  def months(limit: 12)
    open_plans
      .flat_map { |plan| plan.upcoming_billings(as_of: as_of) }
      .group_by { |date, _amount| date.beginning_of_month }
      .sort_by(&:first)
      .first(limit)
      .map { |month, billings| Month.new(month: month, amount: money(billings.sum(BigDecimal("0")) { |_date, amount| amount })) }
  end

  private
    def money(amount)
      Money.new(amount, account.currency)
    end
end
