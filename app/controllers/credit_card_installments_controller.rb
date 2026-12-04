class CreditCardInstallmentsController < ApplicationController
  before_action :set_account, only: %i[new create]
  before_action :set_installment, only: %i[edit update destroy]
  before_action :require_write_permission!

  def new
    @installment = @account.credit_card_installments.new(statement_on: Date.current, statement_number: 1)
  end

  def create
    @installment = @account.credit_card_installments.new(installment_params)

    if @installment.save
      redirect_to account_path(@account, tab: "installments"), notice: t(".success")
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @installment.update(installment_params)
      redirect_to account_path(@account, tab: "installments"), notice: t(".success")
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @installment.destroy!
    redirect_to account_path(@account, tab: "installments"), notice: t(".success")
  end

  private
    def set_account
      @account = accessible_accounts.find(params[:account_id])
      raise ActiveRecord::RecordNotFound unless @account.credit_card?
    end

    def set_installment
      @installment = CreditCardInstallment.where(account_id: accessible_accounts.select(:id)).find(params[:id])
      @account = @installment.account
    end

    def accessible_accounts
      Current.family.accounts.accessible_by(Current.user)
    end

    def require_write_permission!
      require_account_permission!(@account)
    end

    def installment_params
      params.require(:credit_card_installment).permit(
        :name, :installment_amount, :last_installment_amount, :installment_count, :statement_on, :statement_number
      )
    end
end
