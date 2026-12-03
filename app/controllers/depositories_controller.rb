class DepositoriesController < ApplicationController
  include AccountableResource

  permitted_accountable_attributes :id, :interest_enabled, :interest_rate, :interest_withholding_rate
end
