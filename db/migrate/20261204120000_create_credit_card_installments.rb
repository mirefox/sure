class CreateCreditCardInstallments < ActiveRecord::Migration[8.1]
  def change
    create_table :credit_card_installments, id: :uuid do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.string :name, null: false
      t.decimal :installment_amount, precision: 19, scale: 4, null: false
      t.decimal :last_installment_amount, precision: 19, scale: 4
      t.integer :installment_count, null: false
      t.date :first_billing_on, null: false

      t.timestamps
    end

    add_check_constraint :credit_card_installments, "installment_count >= 1", name: "chk_cc_installments_count_positive"
  end
end
