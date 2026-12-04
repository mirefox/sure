class CreditCardStatementMonthsController < ApplicationController
  def show
    @account = Current.family.accounts.accessible_by(Current.user).find(params[:account_id])
    raise ActiveRecord::RecordNotFound unless @account.credit_card?

    period = CreditCard::StatementPeriods.new(@account).find(params[:period])
    raise ActiveRecord::RecordNotFound if period.nil?

    @month = CreditCard::StatementMonth.new(@account, period)
  end
end
