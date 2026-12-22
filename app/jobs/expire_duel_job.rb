# Loads Faraday (ChatMessenger edits the duel's message through it).
require "telegram/bot"

# Runs when a duel's time to answer is up. Safe to run twice, and does
# nothing for a duel that's over or got more time since (its own job comes).
class ExpireDuelJob < ApplicationJob
  queue_as :default

  retry_on ActiveRecord::Deadlocked, wait: :polynomially_longer, attempts: 3

  discard_on ActiveJob::DeserializationError

  def perform(duel)
    Duels::Expiry.new(duel).call
  end
end
