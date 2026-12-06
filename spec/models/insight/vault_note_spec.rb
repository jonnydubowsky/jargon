# frozen_string_literal: true

require "rails_helper"

RSpec.describe Insight::VaultNote do
  let(:article) { create(:article, title: "Example Article", url: "https://example.com/article") }
  let(:insight) { create(:insight, article:, title: "Key Insight") }

  def front_matter_of(path)
    YAML.safe_load(File.read(path).split(/^---\s*$/)[1], permitted_classes: [Date])
  end

  it "writes a markdown note carrying the type: insight front-matter contract" do
    Dir.mktmpdir do |dir|
      result = described_class.new(insight, vault_path: dir).save

      expect(result).to be_written

      path = File.join(dir, "Insights", "#{insight.slug}.md")
      content = File.read(path)
      front_matter = front_matter_of(path)

      expect(front_matter).to include(
        "type" => "insight",
        "id" => insight.nanoid,
        "status" => "active",
        "origin" => "entailment",
        "style_guide" => "house-voice-canon",
        "reader" => "Jonny",
        "evidence_label" => "REPORTED",
        "source" => "https://example.com/article",
        "source_title" => "Example Article"
      )
      expect(front_matter["tags"]).to include("insight", "entailment")
      expect(front_matter["created"]).to eq(insight.created_at.to_date)
      expect(front_matter["modified"]).to eq(Date.current)
      expect(front_matter).to have_key("writing_score")
      expect(front_matter["writing_score"]).to be_nil
      expect(front_matter).not_to have_key("writing_score_source")
      expect(front_matter).not_to have_key("dkr_relations")
      expect(front_matter).not_to have_key("sbpi_dimensions")

      expect(content).to include("The main takeaway from the article.")
      expect(content).to include("## Evidence")
      expect(content).to include("Original text from the source.")
    end
  end

  it "writes dates as bare YAML dates so Bases reads them as dates, not text" do
    Dir.mktmpdir do |dir|
      described_class.new(insight, vault_path: dir).save

      content = File.read(File.join(dir, "Insights", "#{insight.slug}.md"))

      expect(content).to match(/^created: \d{4}-\d{2}-\d{2}$/)
      expect(content).to match(/^modified: \d{4}-\d{2}-\d{2}$/)
    end
  end

  it "preserves keys owned by other systems on re-save and bumps modified" do
    Dir.mktmpdir do |dir|
      described_class.new(insight, vault_path: dir).save
      path = File.join(dir, "Insights", "#{insight.slug}.md")

      enriched = File.read(path).sub(
        "writing_score:\n",
        "writing_score: 0.9\nwriting_score_source: jev-checker-modernbert-v1\n" \
        "dkr_relations:\n- to: \"[[Agentic UI]]\"\n  code: relatedTo\ntags:\n- insight\n- entailment\n- custom-tag\n"
      )
      File.write(path, enriched)

      result = described_class.new(insight, vault_path: dir).save

      expect(result).to be_written
      front_matter = front_matter_of(path)
      expect(front_matter["writing_score"]).to eq(0.9)
      expect(front_matter["writing_score_source"]).to eq("jev-checker-modernbert-v1")
      expect(front_matter["dkr_relations"]).to eq([{ "to" => "[[Agentic UI]]", "code" => "relatedTo" }])
      expect(front_matter["tags"]).to include("insight", "entailment", "custom-tag")
      expect(front_matter["created"]).to eq(insight.created_at.to_date)
    end
  end

  it "keeps a user-archived note archived on re-save" do
    Dir.mktmpdir do |dir|
      described_class.new(insight, vault_path: dir).save
      path = File.join(dir, "Insights", "#{insight.slug}.md")
      File.write(path, File.read(path).sub("status: active", "status: archive"))

      described_class.new(insight, vault_path: dir).save

      expect(front_matter_of(path)["status"]).to eq("archive")
    end
  end

  describe "#record_writing_score" do
    let(:scorer) do
      score = Insight::WritingScore.new(value: 0.82, source: "jev-checker-modernbert-v1")
      instance_double(Insight::WritingScorer::Stub, score:)
    end

    it "stores the score with its source in the saved note" do
      Dir.mktmpdir do |dir|
        described_class.new(insight, vault_path: dir).save
        path = File.join(dir, "Insights", "#{insight.slug}.md")

        result = described_class.new(insight, vault_path: dir).record_writing_score(scorer:)

        expect(result).to be_scored
        expect(front_matter_of(path)).to include(
          "writing_score" => 0.82,
          "writing_score_source" => "jev-checker-modernbert-v1"
        )
      end
    end

    it "scores the insight's own text, not the quoted evidence" do
      Dir.mktmpdir do |dir|
        described_class.new(insight, vault_path: dir).save

        described_class.new(insight, vault_path: dir).record_writing_score(scorer:)

        expect(scorer).to have_received(:score).with("The main takeaway from the article.")
      end
    end

    it "leaves the note untouched while the scorer is the stub" do
      Dir.mktmpdir do |dir|
        described_class.new(insight, vault_path: dir).save
        path = File.join(dir, "Insights", "#{insight.slug}.md")
        saved = File.read(path)

        result = described_class.new(insight, vault_path: dir).record_writing_score

        expect(result).to be_unscored
        expect(File.read(path)).to eq(saved)
      end
    end

    it "skips a note that has not been saved" do
      Dir.mktmpdir do |dir|
        result = described_class.new(insight, vault_path: dir).record_writing_score(scorer:)

        expect(result).to be_skipped
        expect(scorer).not_to have_received(:score)
      end
    end
  end

  it "skips when the vault path is not configured" do
    result = described_class.new(insight, vault_path: nil).save

    expect(result).to be_skipped
    expect(result.detail).to include("JARGON_VAULT_PATH")
  end

  it "refuses to write outside the vault" do
    Dir.mktmpdir do |dir|
      result = described_class.new(insight, vault_path: dir, folder: "..").save

      expect(result).to be_error
    end
  end
end
