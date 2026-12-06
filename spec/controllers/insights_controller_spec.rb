# frozen_string_literal: true

require "rails_helper"

RSpec.describe InsightsController do
  describe "POST #save" do
    before do
      # An explicit destinations param bypasses configured?, so the client
      # itself must be inert: HTTPX is not covered by WebMock here.
      allow(InfranodusClient).to receive(:new).and_return(instance_double(InfranodusClient, configured?: false))
      allow(Insight::InfranodusNote).to receive(:configured?).and_return(false)
      allow(Insight::GitCommit).to receive(:configured?).and_return(false)
    end

    it "writes the vault note and redirects with a notice" do
      insight = create(:insight, title: "Key Insight")

      Dir.mktmpdir do |dir|
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)

        post :save, params: { id: insight.slug }

        expect(response).to redirect_to(insight_path(insight))
        expect(flash[:notice]).to include("Saved markdown note")
        note = File.read(File.join(dir, "Insights", "#{insight.slug}.md"))
        expect(YAML.safe_load(note.split(/^---\s*$/)[1], permitted_classes: [Date])["id"]).to eq(insight.nanoid)
      end
    end

    it "treats the destinations param as authoritative for per-save toggles" do
      insight = create(:insight, title: "Key Insight")

      Dir.mktmpdir do |dir|
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)

        post :save, params: { id: insight.slug, destinations: ["infranodus"] }

        expect(File.exist?(File.join(dir, "Insights", "#{insight.slug}.md"))).to be(false)
      end
    end

    it "guides rather than fails when no destination is configured" do
      insight = create(:insight)
      allow(Insight::VaultNote).to receive(:configured?).and_return(false)

      post :save, params: { id: insight.slug }

      expect(response).to redirect_to(insight_path(insight))
      expect(flash[:alert]).to include("JARGON_VAULT_PATH")
    end
  end

  describe "copy markdown control" do
    render_views

    it "offers the note's markdown to copy, apart from the Save form" do
      insight = create(:insight, title: "Key Insight")

      get :show, params: { id: insight.slug }

      copy = Nokogiri::HTML(response.body).at_css("[data-controller='clipboard']")
      expect(copy.text).to include("Copy markdown")
      expect(copy["data-clipboard-text-value"]).to include("type: insight", "The main takeaway from the article.")
      expect(copy.ancestors("form")).to be_empty
    end
  end

  describe "GET #show" do
    it "loads insight page without N+1 queries" do
      article = create(:article)
      insight = create(:insight, article:)
      create_list(:search, 3, source: insight)

      get :show, params: { id: insight.slug }

      expect(response).to have_http_status(:ok)
    end

    context "with parent insight and similar items" do
      it "loads page without wasteful eager loading" do
        # Create parent insights (roots) that will appear in similar items
        3.times { create(:insight, :parent) }

        article = create(:article)
        parent_insight = create(:insight, :parent, article:)

        get :show, params: { id: parent_insight.slug }

        expect(response).to have_http_status(:ok)
      end
    end
  end
end
