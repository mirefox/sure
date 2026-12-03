require "test_helper"

class DepositoryInterestAccrualJobTest < ActiveJob::TestCase
  test "accrues every deposit account with interest switched on" do
    depository = accounts(:depository).accountable
    depository.update!(interest_enabled: true, interest_rate: 40)

    Depository::InterestAccrual.any_instance.expects(:accrue!).once

    DepositoryInterestAccrualJob.perform_now
  end

  test "keeps going when one account fails" do
    depository = accounts(:depository).accountable
    depository.update!(interest_enabled: true, interest_rate: 40)

    Depository::InterestAccrual.any_instance.stubs(:accrue!).raises(StandardError, "boom")

    assert_difference -> { DebugLogEntry.where(category: "interest_accrual").count }, 1 do
      DepositoryInterestAccrualJob.perform_now
    end
  end
end
