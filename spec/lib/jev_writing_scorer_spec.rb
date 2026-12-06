# frozen_string_literal: true

require "rails_helper"

RSpec.describe JevWritingScorer do
  # A stand-in for the checker command: it drains stdin and prints what the
  # real CLI would print. No spec loads the model.
  def fake_command(dir, body)
    path = File.join(dir, "score")
    File.write(path, "#!/bin/sh\ncat > /dev/null\n#{body}\n")
    File.chmod(0o755, path)
    path
  end

  def scorer(dir, body, **)
    described_class.new(command: fake_command(dir, body), **)
  end

  it "returns the checker's writing_score" do
    Dir.mktmpdir do |dir|
      checker = scorer(dir, %(echo '{"model":"jev-checker-modernbert-v1","writing_score":62.5,"n_sentences":2}'))

      expect(checker.call("First sentence here. Second sentence here.")).to eq(62.5)
    end
  end

  it "passes the text on stdin and asks for markdown cleaning" do
    Dir.mktmpdir do |dir|
      record = File.join(dir, "seen")
      command = File.join(dir, "score")
      File.write(command, %(#!/bin/sh\necho "$@" > #{record}\ncat >> #{record}\necho '{"writing_score":50}'\n))
      File.chmod(0o755, command)

      described_class.new(command:).call("A **bold** claim.")

      expect(File.read(record)).to eq("--format md\nA **bold** claim.")
    end
  end

  it "reads the result even when the model fills stderr with a loading bar" do
    Dir.mktmpdir do |dir|
      body = %(i=0; while [ $i -lt 4000 ]; do echo "loading weights ..............................." >&2; i=$((i+1)); done\n) +
             %(echo '{"writing_score":71.3}')

      expect(scorer(dir, body).call("One sentence to score.")).to eq(71.3)
    end
  end

  describe "when the checker gives no usable score" do
    before { allow(Rails.logger).to receive(:warn) }

    it "returns nil and logs one warning when the command exits non-zero" do
      Dir.mktmpdir do |dir|
        checker = scorer(dir, %(echo '{"writing_score":null,"error":"FileNotFoundError: weights"}'\nexit 2))

        expect(checker.call("One sentence to score.")).to be_nil
        expect(Rails.logger).to have_received(:warn).once.with(/exited 2.*FileNotFoundError/)
      end
    end

    it "returns nil and logs one warning when the command times out" do
      Dir.mktmpdir do |dir|
        checker = scorer(dir, "sleep 5", timeout: 0.3)

        expect(checker.call("One sentence to score.")).to be_nil
        expect(Rails.logger).to have_received(:warn).once.with(/timed out/)
      end
    end

    it "returns nil and logs one warning when the output is not JSON" do
      Dir.mktmpdir do |dir|
        expect(scorer(dir, "echo 'Traceback (most recent call last)'").call("One sentence to score.")).to be_nil
        expect(Rails.logger).to have_received(:warn).once.with(/invalid JSON/)
      end
    end

    it "returns nil and logs one warning when writing_score is null" do
      Dir.mktmpdir do |dir|
        checker = scorer(dir, %(echo '{"writing_score":null,"note":"no scorable sentences"}'))

        expect(checker.call("Too short.")).to be_nil
        expect(Rails.logger).to have_received(:warn).once.with(/no scorable sentences/)
      end
    end

    it "returns nil and logs one warning when the score is outside 0 to 100" do
      Dir.mktmpdir do |dir|
        expect(scorer(dir, %(echo '{"writing_score":140}')).call("One sentence to score.")).to be_nil
        expect(Rails.logger).to have_received(:warn).once
      end
    end

    it "returns nil and logs one warning when the command cannot be started" do
      expect(described_class.new(command: "/nonexistent/score").call("One sentence to score.")).to be_nil
      expect(Rails.logger).to have_received(:warn).once
    end
  end

  it "returns nil for blank text without running the command" do
    allow(Open3).to receive(:popen3)

    expect(described_class.new(command: "/nonexistent/score").call("  ")).to be_nil
    expect(Open3).not_to have_received(:popen3)
  end

  describe ".configured?" do
    it "is false until JEV_WRITING_SCORER_COMMAND is set" do
      expect(described_class).not_to be_configured
    end
  end
end
