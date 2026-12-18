require "telegram/bot"

module Camerton
  # A member's current Telegram profile photo, for the year recap card.
  # Nil when they have none, when their privacy settings hide it from bots,
  # or when Telegram fails: the card then shows their initial instead.
  module MemberAvatar
    ERRORS = [
      Telegram::Bot::Exceptions::ResponseError, TelegramFileDownloader::Error,
      Faraday::Error, SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout
    ].freeze

    # Downloads it into dir (the caller removes it) and returns its path.
    def self.download(telegram_id, dir:)
      photos = TelegramClient.build.api.get_user_profile_photos(user_id: telegram_id.to_i, limit: 1).photos
      largest = photos.first&.max_by { |size| size.width.to_i }
      return unless largest

      TelegramFileDownloader.download(largest.file_id, dir: dir)
    rescue *ERRORS => e
      Rails.logger.warn("[Camerton::MemberAvatar] User #{telegram_id}: #{e.class}: #{e.message}")
      nil
    end
  end
end
