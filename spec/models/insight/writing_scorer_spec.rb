# frozen_string_literal: true

require "rails_helper"

RSpec.describe Insight::WritingScorer do
  describe ".current" do
    it "is the stub until the Jev writing checker is wired in" do
      expect(described_class.current).to be_a(Insight::WritingScorer::Stub)
    end
  end

  describe Insight::WritingScorer::Stub do
    it "returns no score" do
      expect(described_class.new.score("Any sentence at all.")).to be_nil
    end
  end

  describe Insight::WritingScore do
    it "carries a value and the source that produced it" do
      score = described_class.new(value: 0.82, source: "jev-checker-modernbert-v1")

      expect(score.value).to eq(0.82)
      expect(score.source).to eq("jev-checker-modernbert-v1")
    end

    it "rejects a value outside 0 to 1" do
      expect { described_class.new(value: 1.2, source: "jev-checker-modernbert-v1") }
        .to raise_error(ArgumentError)
    end

    it "rejects a score without a source" do
      expect { described_class.new(value: 0.5, source: "") }
        .to raise_error(ArgumentError)
    end
  end
end
