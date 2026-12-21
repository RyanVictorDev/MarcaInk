module Api
  module V1
    class ClosedDaysController < ApplicationController
      before_action :authenticate!
      before_action :require_manager!
      before_action :require_active_subscription!

      def create
        closed = current_studio.closed_days.create!(closed_day_params)
        window = closed.all_day? ? "o dia todo" : "#{closed.as_api[:starts_at]}–#{closed.as_api[:ends_at]}"
        AuditLogger.record!(
          studio: current_studio,
          user: current_user,
          action: "closed_day.created",
          subject: closed,
          summary: "#{current_user.name} fechou #{closed.day.strftime("%d/%m/%Y")} (#{window})"
        )
        affected = closed.affected_appointments.map do |appointment|
          {
            id: appointment.id,
            customer_name: appointment.customer_name,
            customer_phone: appointment.customer_phone,
            starts_at: appointment.starts_at,
            service: appointment.service.name,
            artist: appointment.artist.name
          }
        end
        render json: { closed_day: closed.as_api, affected: affected }, status: :created
      end

      def destroy
        closed = current_studio.closed_days.find(params[:id])
        window = closed.all_day? ? "o dia todo" : "#{closed.as_api[:starts_at]}–#{closed.as_api[:ends_at]}"
        AuditLogger.record!(
          studio: current_studio,
          user: current_user,
          action: "closed_day.removed",
          subject: current_studio,
          summary: "#{current_user.name} reabriu #{closed.day.strftime("%d/%m/%Y")} (#{window})"
        )
        closed.destroy!
        head :no_content
      end

      private

      def closed_day_params
        params.require(:closed_day).permit(:day, :note, :starts_at, :ends_at)
      end
    end
  end
end
