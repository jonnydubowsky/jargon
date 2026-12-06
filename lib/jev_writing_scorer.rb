# frozen_string_literal: true

require "open3"

# Scores a piece of writing with the Jev writing checker, a local command-line
# tool (no model API). Returns the checker's `writing_score`, a number from 0
# to 100 where higher is better, or nil when there is no usable score.
#
# It never raises: a failed, slow, or garbled run logs one warning and returns
# nil, so a caller can never be blocked or failed by the scorer. The score is
# for comparing a draft with its rewrite; it is not a pass or fail gate
# (docs/INSIGHT_SAVE_SPEC.md, "Writing score").
class JevWritingScorer
  SOURCE = "jev-checker-modernbert-v1"
  TIMEOUT = 20

  Failure = Class.new(StandardError)
  private_constant :Failure

  def self.command
    ENV["JEV_WRITING_SCORER_COMMAND"].presence
  end

  def self.configured?
    command.present?
  end

  def self.call(text)
    new.call(text)
  end

  def initialize(command: self.class.command, timeout: TIMEOUT)
    @command = command
    @timeout = timeout
  end

  def call(text)
    return nil if text.blank? || @command.blank?

    score_from(run(text))
  rescue Failure => e
    Rails.logger.warn("[JevWritingScorer] no writing score: #{e.message}")
    nil
  end

  private

  # stdout and stderr are drained on their own threads: the model prints a
  # loading bar on stderr, and an undrained pipe would stall the command.
  def run(text)
    Open3.popen3(@command, "--format", "md") do |stdin, stdout, stderr, wait_thread|
      out = Thread.new { stdout.read }
      err = Thread.new { stderr.read }
      write(stdin, text)

      unless wait_thread.join(@timeout)
        kill(wait_thread.pid)
        [out, err].each(&:kill)
        raise Failure, "timed out after #{@timeout} seconds"
      end

      [out.value, err.value, wait_thread.value]
    end
  rescue SystemCallError => e
    raise Failure, "could not run #{@command} (#{e.class})"
  end

  def write(stdin, text)
    stdin.write(text)
    stdin.close
  rescue Errno::EPIPE
    nil
  end

  def kill(pid)
    Process.kill("KILL", pid)
  rescue Errno::ESRCH
    nil
  end

  def score_from((stdout, stderr, status))
    result = parse(stdout)
    raise Failure, "exited #{status.exitstatus}: #{result&.dig('error') || stderr.to_s.lines.last.to_s.strip}" unless status.success?
    raise Failure, "invalid JSON on stdout" if result.nil?

    score = result["writing_score"]
    raise Failure, result["note"] || result["error"] || "writing_score was null" if score.nil?
    raise Failure, "writing_score #{score.inspect} is not a number from 0 to 100" unless score.is_a?(Numeric) && score.between?(0, 100)

    score.to_f
  end

  def parse(stdout)
    result = JSON.parse(stdout.to_s)
    result.is_a?(Hash) ? result : nil
  rescue JSON::ParserError
    nil
  end
end
