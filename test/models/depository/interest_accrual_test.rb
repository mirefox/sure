require "test_helper"

class Depository::InterestAccrualTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:depository)
    @depository = @account.accountable
    @depository.update!(interest_enabled: true, interest_rate: 36.5, interest_withholding_rate: 0,
                        interest_start_date: Date.new(2025, 3, 1))
    # 36.5% a year is exactly 0.1% a day, which keeps the expected figures readable.
    @account.balances.where(date: ..Date.new(2025, 12, 31)).delete_all
    @account.balances.create!(date: Date.new(2025, 2, 28), balance: 10_000, currency: "USD")
    Account.any_instance.stubs(:sync_later)
  end

  test "compounds daily on the end-of-day balance and books one entry for the month" do
    accrual = Depository::InterestAccrual.new(@depository, as_of: Date.new(2025, 3, 4))

    assert_equal [ 10.00, 10.01, 10.02 ].map(&:to_d), accrual.daily_interest(Date.new(2025, 3, 1)).values

    assert accrual.accrue!

    entry = interest_entry("2025-03")
    assert_equal(-30.03, entry.amount)
    assert_equal Date.new(2025, 3, 3), entry.date
    assert_equal "USD", entry.currency
    assert_equal I18n.t("depositories.interest.category_name"), entry.transaction.category.name
  end

  test "deducts withholding tax from each day's interest" do
    @depository.update!(interest_withholding_rate: 15)

    accrual = Depository::InterestAccrual.new(@depository, as_of: Date.new(2025, 3, 4))

    assert_equal [ 8.50, 8.51, 8.51 ].map(&:to_d), accrual.daily_interest(Date.new(2025, 3, 1)).values
  end

  test "rewrites the month's entry on later runs instead of adding another" do
    Depository::InterestAccrual.new(@depository, as_of: Date.new(2025, 3, 3)).accrue!
    entry = interest_entry("2025-03")
    assert_equal(-20.01, entry.amount)

    # The sync that follows an accrual puts the entry into that day's balance.
    @account.balances.create!(date: Date.new(2025, 3, 2), balance: 10_020.01, currency: "USD")

    assert_no_difference -> { @account.entries.count } do
      Depository::InterestAccrual.new(@depository, as_of: Date.new(2025, 3, 4)).accrue!
    end

    entry.reload
    assert_equal(-30.03, entry.amount)
    assert_equal Date.new(2025, 3, 3), entry.date
  end

  test "books the previous month's last day on the first run of a new month" do
    @depository.update!(interest_start_date: Date.new(2025, 3, 30))

    Depository::InterestAccrual.new(@depository, as_of: Date.new(2025, 4, 1)).accrue!

    assert_equal(-20.01, interest_entry("2025-03").amount)
    assert_nil interest_entry("2025-04")
  end

  test "requests a sync from the first changed date" do
    Account.any_instance.expects(:sync_later).with(window_start_date: Date.new(2025, 3, 3)).once

    Depository::InterestAccrual.new(@depository, as_of: Date.new(2025, 3, 4)).accrue!
  end

  test "leaves an entry the user edited alone" do
    Depository::InterestAccrual.new(@depository, as_of: Date.new(2025, 3, 3)).accrue!
    entry = interest_entry("2025-03")
    entry.update!(amount: -5, user_modified: true)

    Depository::InterestAccrual.new(@depository, as_of: Date.new(2025, 3, 10)).accrue!

    assert_equal(-5, entry.reload.amount)
  end

  test "does nothing when interest is off or there is no balance" do
    @depository.update!(interest_enabled: false)
    assert_not Depository::InterestAccrual.new(@depository, as_of: Date.new(2025, 3, 4)).accrue!

    @depository.update!(interest_enabled: true)
    @account.balances.where(date: ..Date.new(2025, 12, 31)).delete_all
    assert_not Depository::InterestAccrual.new(@depository, as_of: Date.new(2025, 3, 4)).accrue!
    assert_nil interest_entry("2025-03")
  end

  private

    def interest_entry(month)
      @account.entries.find_by(source: Depository::InterestAccrual::SOURCE, external_id: "interest-#{month}")
    end
end
