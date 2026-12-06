# frozen_string_literal: true

require "rails_helper"

RSpec.describe Insight::TurtleFile do
  let(:article) { create(:article, title: "Example Article", url: "https://example.com/article") }
  let(:insight) { create(:insight, article:, title: "Key Insight") }
  let(:subject_iri) { "<https://totem.shur.ai/insights/#{insight.nanoid}>" }

  def saved_turtle(dir)
    Insight::VaultNote.new(insight, vault_path: dir).save
    yield File.join(dir, "Insights", "#{insight.slug}.md") if block_given?
    result = described_class.new(insight, vault_path: dir).save
    [result, File.read(File.join(dir, "Insights", "#{insight.slug}.ttl"))]
  end

  it "writes the note's front matter as triples beside the note" do
    Dir.mktmpdir do |dir|
      result, turtle = saved_turtle(dir)

      expect(result).to be_written
      expect(turtle).to include("@prefix shuriq: <https://shuriq.com/ns/> .")
      expect(turtle).to include("#{subject_iri} a shuriq:Insight")
      expect(turtle).to include(%(shuriq:title "Key Insight"))
      expect(turtle).to include(%(shuriq:id "#{insight.nanoid}"))
      expect(turtle).to include(%(shuriq:created "#{insight.created_at.to_date.iso8601}"^^xsd:date))
      expect(turtle).to include(%(shuriq:status "active"))
      expect(turtle).to include(%(shuriq:tag "insight", "entailment"))
      expect(turtle).to include("shuriq:source <https://example.com/article>")
      expect(turtle).to include(%(shuriq:sourceTitle "Example Article"))
      expect(turtle).to include(%(shuriq:evidenceLabel "REPORTED"))
    end
  end

  it "leaves out keys that have no value" do
    Dir.mktmpdir do |dir|
      _, turtle = saved_turtle(dir)

      expect(turtle).not_to include("writingScore")
    end
  end

  it "carries a recorded writing score and its source" do
    Dir.mktmpdir do |dir|
      _, turtle = saved_turtle(dir) do |note|
        File.write(note, File.read(note).sub(
                           "writing_score:\nwriting_score_source:\n",
                           "writing_score: 62.5\nwriting_score_source: jev-checker-modernbert-v1\n"
                         ))
      end

      expect(turtle).to include(%(shuriq:writingScore "62.5"^^xsd:decimal))
      expect(turtle).to include(%(shuriq:writingScoreSource "jev-checker-modernbert-v1"))
    end
  end

  it "writes relations as annotated RDF-star triples" do
    Dir.mktmpdir do |dir|
      _, turtle = saved_turtle(dir) do |note|
        File.write(note, File.read(note).sub(
                           "writing_score:\n",
                           "dkr_relations:\n- to: \"[[Agentic UI]]\"\n  code: relatedTo\n  note: Shares the event model\nwriting_score:\n"
                         ))
      end

      target = "<https://totem.shur.ai/concepts/agentic-ui>"
      expect(turtle).to include("#{subject_iri} shuriq:relatedTo #{target} .")
      expect(turtle).to include("<< #{subject_iri} shuriq:relatedTo #{target} >>")
      expect(turtle).to include(%(shuriq:note "Shares the event model"))
      expect(turtle).to include(%(shuriq:evidenceLabel "REPORTED" .))
    end
  end

  it "drops a relation whose code is outside the closed vocabulary" do
    Dir.mktmpdir do |dir|
      _, turtle = saved_turtle(dir) do |note|
        File.write(note, File.read(note).sub(
                           "writing_score:\n",
                           "dkr_relations:\n- to: \"[[Agentic UI]]\"\n  code: inventedCode\nwriting_score:\n"
                         ))
      end

      expect(turtle).not_to include("inventedCode")
      expect(turtle).not_to include("<<")
    end
  end

  it "escapes quotes and line breaks in literals" do
    article.update!(title: %(A "quoted"\ntitle))

    Dir.mktmpdir do |dir|
      _, turtle = saved_turtle(dir)

      expect(turtle).to include(%(shuriq:sourceTitle "A \\"quoted\\"\\ntitle"))
    end
  end

  it "skips until the note itself has been saved" do
    Dir.mktmpdir do |dir|
      result = described_class.new(insight, vault_path: dir).save

      expect(result).to be_skipped
      expect(Dir.glob(File.join(dir, "**", "*.ttl"))).to be_empty
    end
  end

  it "skips when the vault path is not configured" do
    expect(described_class.new(insight, vault_path: nil).save).to be_skipped
  end
end
