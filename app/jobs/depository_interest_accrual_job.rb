# Books the day's interest on every deposit account that accrues it. Scheduled
# daily (see config/schedule.yml); each account's month is recomputed from its
# first day, so a missed run is caught up by the next one.
class DepositoryInterestAccrualJob < ApplicationJob
  queue_as :scheduled
  sidekiq_options lock: :until_executed, on_conflict: :log

  def perform
    Depository.where(interest_enabled: true).includes(account: :family).find_each do |depository|
      Depository::InterestAccrual.new(depository).accrue!
    rescue => e
      DebugLogEntry.capture(
        category: "interest_accrual",
        level: "error",
        message: "Interest accrual failed: #{e.class} - #{e.message}",
        source: self.class.name,
        account: depository.account
      )
    end
  end
end
