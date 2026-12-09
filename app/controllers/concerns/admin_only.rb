# frozen_string_literal: true

module AdminOnly
  extend ActiveSupport::Concern

  included { before_action :require_admin }

  private

  def require_admin
    raise ActionController::RoutingError, "Not Found" unless current_user.admin?
  end
end
