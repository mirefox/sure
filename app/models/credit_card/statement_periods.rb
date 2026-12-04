# The billing periods of a credit card, newest first: one per statement the
# bank has cut, plus the period still open. Periods end on the card's statement
# close day (the calendar month end without one). Banks move the close day a
# little from month to month, so an uploaded statement that states its own
# dates wins over the computed ones for that period and the periods around it.
class CreditCard::StatementPeriods
  Period = Data.define(:start_on, :end_on, :statement) do
    def key
      end_on.iso8601
    end

    def open?(today = Date.current)
      end_on >= today
    end

    def range
      start_on..end_on
    end
  end

  # How far a statement's dates may sit from a computed close date and still
  # be taken as that period.
  MATCH_WINDOW = 7

  attr_reader :account, :today

  def initialize(account, today: Date.current)
    @account = account
    @today = today
  end

  def all
    @all ||= build
  end

  def find(key)
    date = Date.iso8601(key.to_s)
    all.find { |period| period.end_on == date }
  rescue Date::Error
    nil
  end

  private
    def build
      first_date = [ transaction_dates.first, statements.map(&:period_start_on).min ].compact.min
      return [] if first_date.nil?

      ends = computed_ends(first_date)
      by_end = {}

      statements.each do |statement|
        index = ends.index { |date| (date - statement.period_end_on).abs <= MATCH_WINDOW }
        next if index.nil?

        ends[index] = statement.period_end_on
        ends[index - 1] = statement.period_start_on - 1 if index.positive? && (ends[index - 1] - (statement.period_start_on - 1)).abs <= MATCH_WINDOW
        by_end[statement.period_end_on] = statement
      end

      ends = ends.uniq.sort
      periods = ends.each_with_index.filter_map do |end_on, index|
        start_on = index.zero? ? first_date : ends[index - 1] + 1
        next if start_on > end_on

        Period.new(start_on: start_on, end_on: end_on, statement: by_end[end_on])
      end

      periods.select { |period| period.statement || period.open?(today) || transactions_in?(period) }.reverse
    end

    def transactions_in?(period)
      transaction_dates.any? { |date| period.range.cover?(date) }
    end

    def transaction_dates
      @transaction_dates ||= account.entries.where(entryable_type: "Transaction").distinct.order(:date).pluck(:date)
    end

    # Every close date from the first one on or after the first transaction
    # to the one closing the period that is open today.
    def computed_ends(first_date)
      ends = []
      month = first_date.beginning_of_month

      loop do
        close = close_date_in(month)
        ends << close if close >= first_date
        break if close >= today

        month = month.next_month
      end

      ends
    end

    def close_date_in(month)
      day = account.accountable.try(:statement_close_day)
      last_day = month.end_of_month.day
      Date.new(month.year, month.month, day.present? ? [ day, last_day ].min : last_day)
    end

    def statements
      @statements ||= account.account_statements
                             .where.not(period_start_on: nil)
                             .where.not(period_end_on: nil)
                             .order(:period_end_on)
                             .to_a
    end
end
