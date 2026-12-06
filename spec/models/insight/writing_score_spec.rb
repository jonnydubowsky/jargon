# frozen_string_literal: true

require "rails_helper"

RSpec.describe Insight do
  let(:insight) { create(:insight, title: "Key Insight") }

  def init_repo(dir)
    system("git", "-C", dir, "init", "-q", exception: true)
    system("git", "-C", dir, "config", "user.email", "test@example.com", exception: true)
    system("git", "-C", dir, "config", "user.name", "Test", exception: true)
    File.write(File.join(dir, "README.md"), "seed\n")
    system("git", "-C", dir, "add", "README.md", exception: true)
    system("git", "-C", dir, "commit", "-q", "-m", "seed", exception: true)
  end

  def commit_subjects(dir)
    `git -C #{dir} log --format=%s`.split("\n")
  end

  describe "#save_to_account" do
    before do
      allow(ScoreWritingJob).to receive(:perform_later)
      allow(Insight::InfranodusNote).to receive(:configured?).and_return(false)
    end

    it "queues the writing score once the note is written, without scoring inline" do
      allow(JevWritingScorer).to receive_messages(configured?: true, call: 62.5)

      Dir.mktmpdir do |dir|
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)

        result = insight.save_to_account(only: [:vault])

        expect(result[:vault]).to be_written
        expect(ScoreWritingJob).to have_received(:perform_later).with(insight, commit: false)
        expect(JevWritingScorer).not_to have_received(:call)
      end
    end

    it "asks for the score to be committed when the save was committed" do
      allow(JevWritingScorer).to receive(:configured?).and_return(true)

      Dir.mktmpdir do |dir|
        init_repo(dir)
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)

        insight.save_to_account(only: %i[vault git])

        expect(ScoreWritingJob).to have_received(:perform_later).with(insight, commit: true)
      end
    end

    it "queues nothing when the checker is not configured" do
      Dir.mktmpdir do |dir|
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)

        insight.save_to_account(only: [:vault])

        expect(ScoreWritingJob).not_to have_received(:perform_later)
      end
    end

    it "still succeeds when the score cannot be queued" do
      allow(JevWritingScorer).to receive(:configured?).and_return(true)
      allow(ScoreWritingJob).to receive(:perform_later).and_raise(StandardError, "queue down")

      Dir.mktmpdir do |dir|
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)

        result = insight.save_to_account(only: [:vault])

        expect(result[:vault]).to be_written
        expect(result).not_to be_error
      end
    end
  end

  describe "#score_writing" do
    it "commits the recorded score to the vault repository when asked" do
      allow(JevWritingScorer).to receive(:call).and_return(62.5)

      Dir.mktmpdir do |dir|
        init_repo(dir)
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)
        allow(ScoreWritingJob).to receive(:perform_later)
        insight.save_to_account(only: %i[vault git])

        insight.score_writing(commit: true)

        expect(commit_subjects(dir).first(2)).to eq(["score(insight): Key Insight", "save(insight): Key Insight"])
      end
    end

    it "refreshes the Turtle file so it carries the recorded score" do
      allow(JevWritingScorer).to receive(:call).and_return(62.5)

      Dir.mktmpdir do |dir|
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)
        allow(ScoreWritingJob).to receive(:perform_later)
        insight.save_to_account(only: %i[vault turtle])

        insight.score_writing

        turtle = File.read(File.join(dir, "Insights", "#{insight.slug}.ttl"))
        expect(turtle).to include(%(shuriq:writingScore "62.5"^^xsd:decimal))
      end
    end

    it "does not create a Turtle file the save did not ask for" do
      allow(JevWritingScorer).to receive(:call).and_return(62.5)

      Dir.mktmpdir do |dir|
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)
        allow(ScoreWritingJob).to receive(:perform_later)
        insight.save_to_account(only: [:vault])

        insight.score_writing

        expect(Dir.glob(File.join(dir, "**", "*.ttl"))).to be_empty
      end
    end

    it "leaves the repository alone when the save was not committed" do
      allow(JevWritingScorer).to receive(:call).and_return(62.5)

      Dir.mktmpdir do |dir|
        init_repo(dir)
        allow(Insight::VaultNote).to receive(:vault_path).and_return(dir)
        insight.save_to_account(only: [:vault])

        insight.score_writing

        expect(commit_subjects(dir)).to eq(["seed"])
      end
    end
  end
end
