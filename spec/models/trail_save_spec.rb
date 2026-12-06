# frozen_string_literal: true

require "rails_helper"

RSpec.describe Trail do
  def trail_with_insights
    trail = Trail.create!
    first = create(:article)
    second = create(:article)
    create(:insight, article: first, title: "First Insight")
    create(:insight, article: second, title: "Second Insight")
    trail.record_opened!(first)
    trail.record_opened!(second)
    trail
  end

  describe "#insights" do
    it "is the complete insights of the articles opened on the trail" do
      trail = trail_with_insights
      create(:insight, title: "Off-trail Insight")

      expect(trail.insights.map(&:title)).to contain_exactly("First Insight", "Second Insight")
    end
  end

  describe "#save_insights" do
    before { allow(Insight::InfranodusNote).to receive(:configured?).and_return(false) }

    it "saves every insight on the trail through the destination registry" do
      trail = trail_with_insights

      Dir.mktmpdir do |dir|
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)

        summary = trail.save_insights(only: [:vault])

        expect(summary).to have_attributes(total: 2, saved: 2, failed: 0)
        expect(Dir.glob(File.join(dir, "Insights", "*.md")).size).to eq(2)
      end
    end

    it "scores each note in turn instead of queueing a checker run per insight" do
      trail = trail_with_insights
      allow(JevWritingScorer).to receive_messages(configured?: true, call: 62.5)
      allow(ScoreWritingJob).to receive(:perform_later)

      Dir.mktmpdir do |dir|
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)

        trail.save_insights(only: [:vault])

        expect(ScoreWritingJob).not_to have_received(:perform_later)
        expect(JevWritingScorer).to have_received(:call).twice
        expect(Dir.glob(File.join(dir, "Insights", "*.md")).map { |f| File.read(f) }).to all(include("writing_score: 62.5"))
      end
    end

    it "keeps going when one insight fails, and counts it" do
      trail = trail_with_insights
      calls = 0
      allow(Insight::VaultNote).to receive(:new).and_wrap_original do |original, *args, **kwargs|
        calls += 1
        raise "disk full" if calls == 1

        original.call(*args, **kwargs)
      end

      Dir.mktmpdir do |dir|
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)

        summary = trail.save_insights(only: [:vault])

        expect(summary).to have_attributes(total: 2, saved: 1, failed: 1)
      end
    end
  end

  describe "#save_insights_later" do
    it "hands the whole trail to one background job" do
      trail = trail_with_insights
      allow(SaveTrailInsightsJob).to receive(:perform_later)

      trail.save_insights_later(only: %i[vault git])

      expect(SaveTrailInsightsJob).to have_received(:perform_later).with(trail, only: %w[vault git], skip: nil)
    end
  end
end
