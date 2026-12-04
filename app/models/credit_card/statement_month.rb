# What one billing period of a credit card holds: the debt carried in, what
# was spent, refunded and paid, the debt carried out and every line behind it.
class CreditCard::StatementMonth
  CategoryTotal = Data.define(:name, :color, :amount)

  attr_reader :account, :period

  delegate :start_on, :end_on, :statement, to: :period

  def initialize(account, period)
    @account = account
    @period = period
  end

  def entries
    @entries ||= account.entries
                        .where(entryable_type: "Transaction", date: period.range, excluded: false)
                        .includes(entryable: { category: :parent })
                        .order(:date, :created_at, :id)
                        .to_a
  end

  def transfer?(entry)
    entry.entryable.transfer?
  end

  def purchases
    entries.reject { |entry| transfer?(entry) }
  end

  def spending
    money(purchases.select { |entry| entry.amount.positive? }.sum(&:amount))
  end

  def refunds
    money(-purchases.select { |entry| entry.amount.negative? }.sum(&:amount))
  end

  def payments
    money(-entries.select { |entry| transfer?(entry) }.sum(&:amount))
  end

  def net_spending
    money(purchases.sum(&:amount))
  end

  def opening_balance
    statement_balance(:opening_balance) || balance_on(start_on - 1)
  end

  def closing_balance
    statement_balance(:closing_balance) || balance_on([ end_on, Date.current ].min)
  end

  # Net spending per top-level category, largest first. Refunds come off the
  # category they were booked to.
  def category_totals
    purchases
      .group_by { |entry| top_category(entry) }
      .map do |category, group|
        CategoryTotal.new(
          name: category&.name || I18n.t("credit_cards.statement_months.uncategorized"),
          color: category&.color,
          amount: money(group.sum(&:amount))
        )
      end
      .reject { |total| total.amount.zero? }
      .sort_by { |total| -total.amount.amount }
  end

  private
    def top_category(entry)
      category = entry.entryable.category
      category&.parent || category
    end

    def statement_balance(field)
      value = statement&.public_send(field)
      value.nil? ? nil : money(value)
    end

    def balance_on(date)
      balance = account.balances.where(currency: account.currency).where("date <= ?", date).order(date: :desc).first
      money(balance&.balance || 0)
    end

    def money(amount)
      Money.new(amount, account.currency)
    end
end
