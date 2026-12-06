# frozen_string_literal: true

namespace :trails do
  desc "Save every insight on a trail to the configured destinations. " \
       "Usage: bin/rails 'trails:save[trail-id]' -- --only=vault,git --skip=infranodus"
  task :save, [:id] => :environment do |_t, args|
    flag = ->(name) { ARGV.find { |arg| arg.start_with?("#{name}=") }&.split("=", 2)&.last }
    keys = ->(value) { value&.split(",")&.map { |key| key.strip.to_sym } }

    trail = Trail.find_by(id: args[:id])
    abort "Trail not found: #{args[:id].inspect}. Pass its id: bin/rails 'trails:save[12]'" unless trail

    summary = trail.save_insights(
      only: keys.call(flag.call("--only") || ENV.fetch("ONLY", nil)),
      skip: keys.call(flag.call("--skip") || ENV.fetch("SKIP", nil))
    )

    puts "#{trail.display_name}: #{summary.notice}"
    abort if summary.total.positive? && summary.saved.zero?
  end
end
