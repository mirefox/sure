# A purchase the card bank splits across several statements, or a payment it
# defers to a later one. Only the part still to come is tracked here: each
# installment reaches the account as an ordinary transaction once its
# statement is imported, so nothing in this table touches the balance.
#
# A plan is anchored on the statement its first installment appears on and
# moves one calendar month per installment. Bank statements print the current
# installment ("5 / 6") rather than the first, so the form takes that pair and
# works the anchor out from it.
class CreditCardInstallment < ApplicationRecord
  include Monetizable

  MAX_INSTALLMENTS = 120

  belongs_to :account

  attribute :statement_on, :date
  attribute :statement_number, :integer

  monetize :installment_amount, :last_installment_amount, :remaining_amount

  before_validation :anchor_from_statement

  validates :name, presence: true
  validates :installment_amount, numericality: { greater_than: 0 }
  validates :last_installment_amount, numericality: { greater_than: 0 }, allow_nil: true
  validates :installment_count, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: MAX_INSTALLMENTS }
  validates :first_billing_on, presence: true
  validates :statement_number,
            numericality: { only_integer: true, greater_than_or_equal_to: 1 },
            allow_nil: true
  validate :statement_number_within_count
  validate :account_is_credit_card

  scope :ordered, -> { order(:first_billing_on, :name) }

  delegate :currency, to: :account

  # The statement dates, in order. Stepping from the anchor each time keeps a
  # month-end anchor on month ends: the 31st falls to the 28th in February and
  # returns to the 31st in March.
  def billing_dates
    return [] if first_billing_on.blank? || installment_count.blank?

    Array.new(installment_count) { |index| first_billing_on >> index }
  end

  def amount_for(number)
    number == installment_count && last_installment_amount.present? ? last_installment_amount : installment_amount
  end

  def billed_count(as_of: Date.current)
    billing_dates.count { |date| date <= as_of }
  end

  def remaining_count(as_of: Date.current)
    installment_count - billed_count(as_of: as_of)
  end

  def remaining_amount(as_of: Date.current)
    billed = billed_count(as_of: as_of)
    ((billed + 1)..installment_count).sum(BigDecimal("0")) { |number| amount_for(number) }
  end

  def next_billing_on(as_of: Date.current)
    billing_dates.find { |date| date > as_of }
  end

  def last_billing_on
    billing_dates.last
  end

  def total_amount
    (1..installment_count).sum(BigDecimal("0")) { |number| amount_for(number) }
  end

  def total_amount_money
    Money.new(total_amount, currency)
  end

  def completed?(as_of: Date.current)
    remaining_count(as_of: as_of).zero?
  end

  # [[date, amount], ...] for the installments still to come.
  def upcoming_billings(as_of: Date.current)
    billing_dates.each_with_index.filter_map do |date, index|
      [ date, amount_for(index + 1) ] if date > as_of
    end
  end

  # The statement the edit form starts from: the first one, as installment 1.
  def statement_on
    super || first_billing_on
  end

  def statement_number
    super || (first_billing_on.present? ? 1 : nil)
  end

  private
    def anchor_from_statement
      on = attributes["statement_on"]
      number = attributes["statement_number"]
      return if on.blank? || number.blank? || number.to_i < 1

      self.first_billing_on = on << (number.to_i - 1)
    end

    def statement_number_within_count
      number = attributes["statement_number"]
      return if number.blank? || installment_count.blank?
      return if number.to_i <= installment_count

      errors.add(:statement_number, :less_than_or_equal_to, count: installment_count)
    end

    def account_is_credit_card
      return if account.nil? || account.credit_card?

      errors.add(:account, :invalid)
    end
end
