# frozen_string_literal: true

module Api
  # Fills in the payment form's amount from the dates it covers.
  class RangeDuesController < BaseController
    def show
      group = params[:group_id].present? ? current_user.groups.find(params[:group_id]) : nil
      people = group ? group.users : User.where(id: [ current_user.id, *current_user.friends.ids ])
      debtor = people.find(params[:payer_id])
      creditor = people.find(params[:recipient_id])
      currency = Currency.find_by!(code: params[:currency_code])
      dates = Date.parse(params[:covers_from].to_s)..Date.parse(params[:covers_to].to_s)
      return render json: { error: "The dates end before they start" }, status: :unprocessable_entity if dates.none?
      return head :not_found unless group || [ debtor.id, creditor.id ].include?(current_user.id)

      except = Settlement.find_by(id: params[:except_id], payer_id: [ debtor.id, creditor.id ])
      due = RangeDue.call(debtor:, creditor:, currency:, dates:, group:, except:)
      render json: { amount: money_json(due).merge(input: due.to_input) }
    rescue Date::Error
      render json: { error: "Choose both dates" }, status: :unprocessable_entity
    end
  end
end
