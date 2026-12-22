# Loads Faraday, whose errors are retried below (ChatMessenger sends through it).
require "telegram/bot"

# Re-checks a chat's achievements, and the жмихкоїни for its shares and
# reviews, after something they count changed (a
# score, a removed review, a merge of two releases), and every morning
# (CheckAllAchievementsJob).
class CheckAchievementsJob < ApplicationJob
  queue_as :default

  retry_on Faraday::ConnectionFailed, Faraday::TimeoutError, ActiveRecord::Deadlocked, wait: :polynomially_longer, attempts: 3

  discard_on ActiveJob::DeserializationError

  # Safe to run twice: each announces only what changed since the last
  # run, under the chat's row lock.
  def perform(chat)
    Zhmykhcoins::MusicRewards.new(chat).sync
    Achievements::Checker.new(chat).call
    Achievements::Streaks.new(chat).call
  end
end
