# frozen_string_literal: true

require "rails_helper"

RSpec.describe Insight::GitCommit do
  let(:insight) { create(:insight, title: "Key Insight") }

  def init_repo(dir)
    system("git", "-C", dir, "init", "-q", exception: true)
    system("git", "-C", dir, "config", "user.email", "test@example.com", exception: true)
    system("git", "-C", dir, "config", "user.name", "Test", exception: true)
    File.write(File.join(dir, "README.md"), "seed\n")
    system("git", "-C", dir, "add", "README.md", exception: true)
    system("git", "-C", dir, "commit", "-q", "-m", "seed", exception: true)
  end

  def commit_messages(dir)
    `git -C #{dir} log --format=%s`.split("\n")
  end

  it "skips when the vault is not a git repository" do
    Dir.mktmpdir do |dir|
      result = described_class.new(insight, vault_path: dir).save

      expect(result).to be_skipped
      expect(result.detail).to include("not a git repository")
    end
  end

  it "skips when the vault note has not been written" do
    Dir.mktmpdir do |dir|
      init_repo(dir)

      result = described_class.new(insight, vault_path: dir).save

      expect(result).to be_skipped
      expect(result.detail).to include("not written")
    end
  end

  it "commits the written note locally and reports the short sha" do
    Dir.mktmpdir do |dir|
      init_repo(dir)
      Insight::VaultNote.new(insight, vault_path: dir).save

      result = described_class.new(insight, vault_path: dir).save

      expect(result).to be_committed
      expect(result.commit_sha).to be_present
      expect(commit_messages(dir).first).to eq("save(insight): Key Insight")
    end
  end

  it "commits the Turtle file together with its note" do
    Dir.mktmpdir do |dir|
      init_repo(dir)
      Insight::VaultNote.new(insight, vault_path: dir).save
      Insight::TurtleFile.new(insight, vault_path: dir).save

      result = described_class.new(insight, vault_path: dir).save

      expect(result).to be_committed
      committed = `git -C #{dir} show --name-only --format= HEAD`.split("\n")
      expect(committed).to contain_exactly("Insights/#{insight.slug}.md", "Insights/#{insight.slug}.ttl")
    end
  end

  it "does not commit twice when the note content is unchanged" do
    Dir.mktmpdir do |dir|
      init_repo(dir)
      Insight::VaultNote.new(insight, vault_path: dir).save
      described_class.new(insight, vault_path: dir).save

      result = described_class.new(insight, vault_path: dir).save

      expect(result).to be_unchanged
      expect(commit_messages(dir).count("save(insight): Key Insight")).to eq(1)
    end
  end

  it "never pushes" do
    Dir.mktmpdir do |dir|
      init_repo(dir)
      Insight::VaultNote.new(insight, vault_path: dir).save

      calls = []
      allow(Open3).to receive(:capture2e).and_wrap_original do |original, *args|
        calls << args
        original.call(*args)
      end

      described_class.new(insight, vault_path: dir).save

      expect(calls.flatten).not_to include("push")
    end
  end
end
