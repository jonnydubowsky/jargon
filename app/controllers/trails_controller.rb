# frozen_string_literal: true

class TrailsController < ApplicationController
  def index
    @trails = Trail.joins(:trail_steps).distinct.order(created_at: :desc).limit(50).includes(:trail_steps)
  end

  def show
    @trail = Trail.find(params[:id])
  end

  def create
    session[:trail_id] = nil
    redirect_to root_path, notice: "Started a new trail."
  end

  def update
    trail = Trail.find(params[:id])
    trail.update!(name: params[:trail][:name].presence)
    redirect_to trail
  end

  def save
    trail = Trail.find(params[:id])
    count = trail.insights.count

    if count.zero?
      redirect_to trail, alert: "This trail has no insights to save yet."
    elsif Insight::SaveDestinations.configured.empty?
      redirect_to trail, alert: "Set JARGON_VAULT_PATH to save markdown notes, or INFRANODUS_API_KEY to export to InfraNodus."
    else
      trail.save_insights_later
      redirect_to trail, notice: "Saving #{helpers.pluralize(count, 'insight')} from this trail in the background."
    end
  end
end
