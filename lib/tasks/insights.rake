# frozen_string_literal: true

namespace :insights do
  desc "Save an insight to all configured destinations. " \
       "Usage: bin/rails 'insights:save[slug-or-nanoid]' -- --only=vault,git --skip=infranodus " \
       "(ONLY=/SKIP= env vars also work)"
  task :save, [:identifier] => :environment do |_t, args|
    flag = ->(name) { ARGV.find { |arg| arg.start_with?("#{name}=") }&.split("=", 2)&.last }
    keys = ->(value) { value&.split(",")&.map { |key| key.strip.to_sym } }

    identifier = args[:identifier].presence || ENV["INSIGHT"].presence
    abort "Pass an insight slug or nanoid: bin/rails 'insights:save[slug-or-nanoid]'" if identifier.blank?

    insight = Insight.resolve_identifier(identifier)
    abort "Insight not found: #{identifier}" unless insight

    # A rake process exits before a background job would run, so the writing
    # score is recorded as soon as the save is done.
    ActiveJob::Base.queue_adapter = :inline

    result = insight.save_to_account(
      only: keys.call(flag.call("--only") || ENV.fetch("ONLY", nil)),
      skip: keys.call(flag.call("--skip") || ENV.fetch("SKIP", nil))
    )

    puts result.notice
    abort "No destination configured or selected." if result.unconfigured?
    abort if result.all_failed?
  end
end
