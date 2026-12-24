# Loads Faraday, whose errors are retried below (ChatMessenger sends through it).
require "telegram/bot"

class AnnounceReleaseJob < ApplicationJob
  queue_as :default

  # A release still pending after the last attempt stays pending and its share
  # unannounced; sharing it again starts a new lookup.
  retry_on Camerton::YoutubeOembed::TransientError,
    Camerton::Itunes::TransientError,
    Camerton::SpotifyPage::TransientError,
    OpenAI::Errors::APIConnectionError,
    OpenAI::Errors::InternalServerError,
    OpenAI::Errors::RateLimitError,
    Faraday::ConnectionFailed,
    Faraday::TimeoutError,
    wait: :polynomially_longer,
    attempts: 5

  discard_on ActiveJob::DeserializationError

  def perform(share)
    Camerton::ReleaseResolver.new(share.release).call
    share.reload # the release may have been merged into another one
    Camerton::DiscogsDetails.new(share.release).call
    Camerton::MissingYear.new(share.release).call
    Camerton::ShareAnnouncement.new(share).deliver
    # The reply doesn't wait for the other platforms (MusicBrainz alone
    # takes a few seconds): their links are added to it once found.
    Camerton::CrossLinker.new(share.release).call
    Camerton::ShareAnnouncement.new(share.reload).update_links
    # Achievements count shares by their Discogs year, known only now.
    CheckAchievementsJob.perform_later(share.chat)
  end
end
