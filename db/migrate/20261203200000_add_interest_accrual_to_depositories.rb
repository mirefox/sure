class AddInterestAccrualToDepositories < ActiveRecord::Migration[8.1]
  def change
    add_column :depositories, :interest_enabled, :boolean, default: false, null: false
    add_column :depositories, :interest_rate, :decimal, precision: 10, scale: 4
    add_column :depositories, :interest_withholding_rate, :decimal, precision: 10, scale: 4, default: 0, null: false
    add_column :depositories, :interest_start_date, :date
  end
end
