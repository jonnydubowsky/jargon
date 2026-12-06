# frozen_string_literal: true

require "rails_helper"

RSpec.describe Insight::InfranodusNote do
  let(:insight) { create(:insight, title: "Key Insight") }
  let(:client) { instance_double(InfranodusClient, configured?: true) }

  it "creates a statement keyed by entailment:{nanoid} on the entailment-insights graph" do
    allow(client).to receive(:statements_for).with(name: "entailment-insights").and_return([])

    expect(client).to receive(:graph_and_statements) do |payload|
      expect(payload[:name]).to eq("entailment-insights")
      expect(payload[:statements].length).to eq(1)
      expect(payload[:statements].first).to include("entailment:#{insight.nanoid}")
      expect(payload[:statements].first).to include("(from: #{insight.article.title})")
      expect(payload[:categories]).to eq([["entailment:#{insight.nanoid}"]])
      expect(payload[:save]).to be(true)
      {}
    end

    result = described_class.new(insight, client:).save

    expect(result.status).to eq(:created)
    expect(result.detail).to include("entailment-insights")
  end

  it "updates the existing statement when the identity token already exists" do
    existing = { "id" => 42, "content" => "older text [entailment:#{insight.nanoid}]" }
    allow(client).to receive(:statements_for).and_return([existing])

    expect(client).to receive(:update_statements) do |name:, edits:|
      expect(name).to eq("entailment-insights")
      expect(edits.length).to eq(1)
      expect(edits.first[:statementId]).to eq(42)
      expect(edits.first[:content]).to be_a(String)
      {}
    end

    result = described_class.new(insight, client:).save

    expect(result.status).to eq(:updated)
  end

  it "stubs without an API key so the rest of the fan-out continues" do
    unconfigured = instance_double(InfranodusClient, configured?: false)

    result = described_class.new(insight, client: unconfigured).save

    expect(result).to be_stubbed
    expect(result.detail).to include("INFRANODUS_API_KEY")
  end

  it "reports an error instead of raising when the API fails" do
    allow(client).to receive(:statements_for).and_raise(InfranodusClient::Error)

    result = described_class.new(insight, client:).save

    expect(result).to be_error
  end
end
