# frozen_string_literal: true

require "rails_helper"

RSpec.describe TrailsController do
  render_views

  describe "GET #index" do
    it "lists trails that have steps, newest first" do
      old_trail = Trail.create!(created_at: 2.days.ago)
      old_trail.record_search!("older question")
      new_trail = Trail.create!
      new_trail.record_search!("newer question")
      Trail.create! # empty, hidden

      get :index

      expect(response).to have_http_status(:ok)
      expect(response.body.index("newer question")).to be < response.body.index("older question")
      expect(response.body).not_to include("Untitled trail")
    end
  end

  describe "GET #show" do
    it "renders the trail's steps in order" do
      trail = Trail.create!
      trail.record_search!("ruby fibers")
      trail.record_opened!(create(:article, title: "Fibers Deep Dive"))

      get :show, params: { id: trail.id }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("ruby fibers")
      expect(response.body).to include("Fibers Deep Dive")
    end
  end

  describe "PATCH #update" do
    it "renames the trail" do
      trail = Trail.create!(name: "old")

      patch :update, params: { id: trail.id, trail: { name: "new name" } }

      expect(trail.reload.name).to eq("new name")
      expect(response).to redirect_to(trail)
    end
  end

  describe "POST #create" do
    it "starts a fresh trail by clearing the session" do
      session[:trail_id] = Trail.create!.id

      post :create

      expect(session[:trail_id]).to be_nil
      expect(response).to redirect_to(root_path)
    end
  end

  describe "POST #save" do
    def trail_with_insight
      trail = Trail.create!
      article = create(:article)
      create(:insight, article:)
      trail.record_opened!(article)
      trail
    end

    before { allow(SaveTrailInsightsJob).to receive(:perform_later) }

    it "queues one background save for the trail's insights" do
      trail = trail_with_insight
      allow(Insight::VaultNote).to receive(:configured?).and_return(true)

      post :save, params: { id: trail.id }

      expect(SaveTrailInsightsJob).to have_received(:perform_later).with(trail, only: nil, skip: nil)
      expect(response).to redirect_to(trail_path(trail))
      expect(flash[:notice]).to include("Saving 1 insight")
    end

    it "explains what to configure when no destination is set up" do
      trail = trail_with_insight
      Insight::SaveDestinations::DESTINATIONS.each { |destination| allow(destination).to receive(:configured?).and_return(false) }

      post :save, params: { id: trail.id }

      expect(SaveTrailInsightsJob).not_to have_received(:perform_later)
      expect(flash[:alert]).to include("JARGON_VAULT_PATH")
    end

    it "says so when the trail has nothing to save" do
      trail = Trail.create!

      post :save, params: { id: trail.id }

      expect(SaveTrailInsightsJob).not_to have_received(:perform_later)
      expect(flash[:alert]).to include("no insights")
    end
  end
end
