require "test_helper"

class CreditCardInstallmentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @account = accounts(:credit_card)
  end

  test "creates a plan from the installment a statement shows" do
    assert_difference -> { @account.credit_card_installments.count }, 1 do
      post account_installments_path(@account), params: {
        credit_card_installment: {
          name: "Mango", installment_amount: "766.66", installment_count: "6",
          statement_on: "2026-11-29", statement_number: "3"
        }
      }
    end

    plan = @account.credit_card_installments.last
    assert_equal Date.new(2026, 9, 29), plan.first_billing_on
    assert_redirected_to account_path(@account, tab: "installments")
  end

  test "re-renders the form when the plan is invalid" do
    assert_no_difference -> { CreditCardInstallment.count } do
      post account_installments_path(@account), params: {
        credit_card_installment: { name: "", installment_amount: "0", installment_count: "3",
                                   statement_on: "2026-11-29", statement_number: "1" }
      }
    end

    assert_response :unprocessable_entity
  end

  test "updates and deletes a plan" do
    plan = @account.credit_card_installments.create!(name: "Old", installment_amount: 10, installment_count: 2,
                                                     statement_on: Date.new(2026, 11, 29), statement_number: 1)

    patch installment_path(plan), params: { credit_card_installment: { name: "New", statement_on: "2026-11-29", statement_number: "2" } }
    assert_equal "New", plan.reload.name
    assert_equal Date.new(2026, 10, 29), plan.first_billing_on

    assert_difference -> { CreditCardInstallment.count }, -1 do
      delete installment_path(plan)
    end
    assert_redirected_to account_path(@account, tab: "installments")
  end

  test "renders the form and the installments tab" do
    @account.credit_card_installments.create!(name: "Shown plan", installment_amount: 10, installment_count: 12,
                                              statement_on: Date.current, statement_number: 1)

    get new_account_installment_path(@account)
    assert_response :success

    get account_path(@account, tab: "installments")
    assert_response :success
    assert_select "[data-testid=installment-plan]", text: /Shown plan/
  end

  test "a read-only share cannot add a plan" do
    sign_in users(:family_member)

    assert_no_difference -> { CreditCardInstallment.count } do
      post account_installments_path(@account), params: {
        credit_card_installment: { name: "X", installment_amount: "1", installment_count: "1",
                                   statement_on: "2026-11-29", statement_number: "1" }
      }
    end
  end

  test "refuses an account that is not a credit card" do
    get new_account_installment_path(accounts(:depository))
    assert_response :not_found
  end
end
