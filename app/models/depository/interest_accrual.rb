# Accrues daily interest on a deposit account that pays it, the way Turkish
# "günlük faizli" and term-deposit accounts do: each day the end-of-day
# balance earns rate / 365, less withholding tax, and that interest itself
# earns interest from the next day on.
#
# The bank credits every day, but a line per day would bury the account's
# real activity, so a month's interest is kept as one income entry. Each run
# recomputes the month from its first day and rewrites that entry, so a
# corrected balance or a changed rate is reflected the next time it runs.
class Depository::InterestAccrual
  SOURCE = "interest_accrual"
  DAYS_IN_YEAR = 365
  CATEGORY_NAME_KEY = "depositories.interest.category_name"
  CATEGORY_COLOR = "#4da568"
  CATEGORY_ICON = "piggy-bank"

  attr_reader :depository, :as_of

  # `as_of` is the family's today: interest is accrued through yesterday,
  # whose end-of-day balance is final.
  def initialize(depository, as_of: nil)
    @depository = depository
    @as_of = as_of || Time.use_zone(family.resolved_time_zone) { Date.current }
  end

  def accrue!
    return false unless depository.accrues_interest? && account&.active?

    changed_from = months_to_process.filter_map { |month_start| accrue_month(month_start) }.min
    account.sync_later(window_start_date: changed_from) if changed_from
    changed_from.present?
  end

  # Net interest for each day of the month, in date order, for the days that
  # have ended. Public so the account page or a test can show the breakdown.
  def daily_interest(month_start)
    days = accrual_days(month_start)
    return {} if days.none?

    entry = monthly_entry(month_start)
    accrued = 0.to_d

    days.each_with_object({}) do |day, result|
      base = balance_on(day) + accrued
      # The month's own entry is already in balances from its date on; take
      # it out so the running total is not counted twice.
      base += entry.amount if entry&.persisted? && entry.date <= day
      interest = base.positive? ? (base * daily_rate).round(2) : 0.to_d
      accrued += interest
      result[day] = interest
    end
  end

  private

    def account
      depository.account
    end

    def family
      account.family
    end

    def start_date
      depository.interest_start_date || as_of
    end

    def last_accrued_day
      as_of - 1.day
    end

    # The previous month is included so its last day is still booked when
    # the job first runs in the new month.
    def months_to_process
      [ last_accrued_day.prev_month.beginning_of_month, last_accrued_day.beginning_of_month ].uniq.select do |month_start|
        month_start.end_of_month >= start_date
      end
    end

    def accrual_days(month_start)
      from = [ month_start, start_date ].max
      to = [ month_start.end_of_month, last_accrued_day ].min
      from > to ? [] : (from..to).to_a
    end

    def daily_rate
      @daily_rate ||= depository.interest_rate.to_d / 100 / DAYS_IN_YEAR *
        (1 - depository.interest_withholding_rate.to_d / 100)
    end

    # Returns the first date whose balance changed, or nil when nothing did.
    def accrue_month(month_start)
      interest = daily_interest(month_start)
      total = interest.values.sum.round(2)
      return nil if total.zero?

      entry = monthly_entry(month_start)
      # A user who edits the entry has the last word on it.
      return nil if entry&.persisted? && entry.user_modified?

      date = interest.keys.max
      amount = -total
      return nil if entry&.persisted? && entry.amount == amount && entry.date == date

      previous_date = entry&.persisted? ? entry.date : date
      I18n.with_locale(family.locale.presence || I18n.default_locale) do
        if entry&.persisted?
          entry.update!(amount: amount, date: date, name: entry_name(month_start))
        else
          account.entries.create!(
            date: date,
            name: entry_name(month_start),
            amount: amount,
            currency: account.currency,
            source: SOURCE,
            external_id: external_id(month_start),
            entryable: Transaction.new(category: interest_category)
          )
        end
      end
      @monthly_entries&.delete(month_start)

      [ previous_date, date ].min
    end

    def monthly_entry(month_start)
      @monthly_entries ||= {}
      return @monthly_entries[month_start] if @monthly_entries.key?(month_start)

      @monthly_entries[month_start] = account.entries.find_by(source: SOURCE, external_id: external_id(month_start))
    end

    def external_id(month_start)
      "interest-#{month_start.strftime("%Y-%m")}"
    end

    def entry_name(month_start)
      I18n.t("depositories.interest.entry_name", month: I18n.l(month_start, format: "%B %Y"))
    end

    def interest_category
      family.categories
            .create_with(color: CATEGORY_COLOR, lucide_icon: CATEGORY_ICON)
            .find_or_create_by!(name: I18n.t(CATEGORY_NAME_KEY))
    end

    # End-of-day balance in the account's currency, carried forward over days
    # without a balance row.
    def balance_on(day)
      balance_rows.reverse_each.find { |row| row.date <= day }&.balance&.to_d || 0.to_d
    end

    # The rows of the months being accrued, plus the last one before them to
    # carry into their first day.
    def balance_rows
      @balance_rows ||= begin
        scope = account.balances.where(currency: account.currency)
        window_start = months_to_process.min || last_accrued_day
        carried = scope.where(date: ...window_start).order(date: :desc).first
        [ carried, *scope.where(date: window_start..last_accrued_day).order(:date) ].compact
      end
    end
end
