module Camerton
  # A reply to a share (or to the bot's announcement of it) is feedback.
  # Text is stored as written right away; a voice or video note is
  # transcribed in the background first (TranscribeReviewJob).
  class ReviewRecorder
    MEDIA_SOURCES = %i[voice video_note].freeze

    def initialize(message:, chat:)
      @message = message
      @chat = chat
    end

    # Returns the feedback's source (:text, :voice or :video_note), or nil
    # when the message isn't feedback.
    def call
      share = replied_share
      return unless share

      if media_source
        enqueue_transcription(share)
      elsif text.present? && !bot_command?
        ReviewWriter.new(share: share, user: user)
          .write(telegram_message_id: @message[:message_id], source: :text, text: text, sent_at: sent_at)
        :text
      end
    end

    private

    def replied_share
      RepliedShare.find(chat: @chat, reply_to_message: @message[:reply_to_message], replied_at: sent_at)
    end

    def media_source
      MEDIA_SOURCES.find { |source| @message[source].present? }
    end

    # Voice and video notes can't be edited by their author; an edited one is
    # Telegram re-sending it, so it isn't transcribed again (but is still
    # feedback, which keeps the mode handler off it).
    def enqueue_transcription(share)
      unless @message[:edit_date].present?
        TranscribeReviewJob.perform_later(
          share, user,
          telegram_message_id: @message[:message_id],
          file_id: @message[media_source][:file_id],
          source: media_source.to_s,
          caption: @message[:caption],
          sent_at: sent_at
        )
      end

      media_source
    end

    def text
      @message[:text] || @message[:caption]
    end

    # "@bot оцінки" or "/menu" (ReleaseMenu) in reply to a share asks about
    # it; it isn't feedback. A slash command is told by Telegram's entity,
    # so a review that starts with "/" still counts.
    def bot_command?
      text.downcase.start_with?(BotMention.text) ||
        Array(@message[:entities]).any? { |entity| entity[:type] == "bot_command" && entity[:offset].to_i.zero? }
    end

    def sent_at
      Time.zone.at(@message[:date])
    end

    def user
      @user ||= ChatMembers::Resolver.new(chat: @chat, from: @message[:from]).call
    end
  end
end
