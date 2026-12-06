# frozen_string_literal: true

require "rails_helper"

RSpec.describe Insight::SaveDestinations do
  let(:insight) { create(:insight) }

  def fake_result(status)
    Insight::VaultNote::Result.new(status:, path: nil, detail: "#{status} detail")
  end

  def stub_configuration(vault: true, infranodus: false, git: false)
    allow(Insight::VaultNote).to receive(:configured?).and_return(vault)
    allow(Insight::InfranodusNote).to receive(:configured?).and_return(infranodus)
    allow(Insight::GitCommit).to receive(:configured?).and_return(git)
    allow(Insight::TurtleFile).to receive(:configured?).and_return(false)
  end

  describe ".run" do
    it "fans out to every configured destination by default" do
      stub_configuration(vault: true, infranodus: false, git: true)
      allow(Insight::VaultNote).to receive(:new).and_return(double(save: fake_result(:written)))
      allow(Insight::GitCommit).to receive(:new).and_return(double(save: fake_result(:unchanged)))

      result = described_class.run(insight)

      expect(result.results.keys).to eq(%i[vault git])
      expect(result[:vault].status).to eq(:written)
      expect(result[:git].status).to eq(:unchanged)
      expect(result).not_to be_unconfigured
      expect(result).not_to be_error
    end

    it "honors only: and skip:" do
      stub_configuration(vault: true, infranodus: true, git: true)
      allow(Insight::VaultNote).to receive(:new).and_return(double(save: fake_result(:written)))
      allow(Insight::InfranodusNote).to receive(:new).and_return(double(save: fake_result(:created)))

      result = described_class.run(insight, only: %i[vault infranodus], skip: [:infranodus])

      expect(result.results.keys).to eq(%i[vault])
    end

    it "isolates a destination failure from the others" do
      stub_configuration(vault: true, infranodus: false, git: true)
      allow(Insight::VaultNote).to receive(:new).and_raise(StandardError, "boom")
      allow(Insight::GitCommit).to receive(:new).and_return(double(save: fake_result(:committed)))

      result = described_class.run(insight)

      expect(result[:vault].status).to eq(:error)
      expect(result[:git].status).to eq(:committed)
      expect(result).to be_error
    end

    it "reports unconfigured when every destination is skipped or stubbed" do
      stub_configuration(vault: false, infranodus: false, git: false)

      result = described_class.run(insight)

      expect(result.results).to be_empty
      expect(result).to be_unconfigured
    end
  end
end
