# frozen_string_literal: true

require "rails_helper"

RSpec.describe ScoreWritingJob do
  it "records the writing score on the saved note" do
    insight = create(:insight)
    allow(JevWritingScorer).to receive(:call).and_return(62.5)

    Dir.mktmpdir do |dir|
      allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)
      insight.save_to_account(only: [:vault])

      described_class.perform_now(insight)

      note = File.read(File.join(dir, "Insights", "#{insight.slug}.md"))
      expect(note).to include("writing_score: 62.5", "writing_score_source: jev-checker-modernbert-v1")
    end
  end
end
