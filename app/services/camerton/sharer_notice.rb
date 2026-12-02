require "telegram/bot"

module Camerton
  # Tells whoever brought a release to this chat first (ReleaseOwners: the
  # first sharer, or the member who imported it before that) that it got a
  # score, as a reply to the review's latest message: "@olya, твій реліз
  # оцінили на 7/10 👍". Later sharers aren't mentioned; nor is anyone when
  # the owner is the reviewer.
  # Cosmetic like ReviewReaction: a failure is logged, not retried, so it
  # never costs another scoring call.
  class SharerNotice
    def initialize(review)
      @review = review
      @chat = review.chat
    end

    # The transaction rolls back the assistant message if sending fails.
    def call
      return unless @review.score

      message = @review.messages.order(:sent_at, :id).last
      return unless message

      body = text
      return unless body

      Message.transaction do
        reply = @chat.messages.create!(role: :assistant, content: body)
        ChatMessenger.new(chat: @chat).deliver(reply, reply_to: message.telegram_message_id, parse_mode: "HTML")
      end
    rescue Telegram::Bot::Exceptions::ResponseError, Faraday::Error => e
      Rails.logger.warn("[Camerton::SharerNotice] Review #{@review.id}: #{e.class}: #{e.message}")
    end

    # HTML for Telegram, or nil when the reviewer owns the release.
    def text
      owner = owner_user
      return if owner.nil? || owner.id == @review.user_id

      emoji = ReviewReaction::EMOJIS.fetch(@review.label)
      "#{Formatting.mention(owner, @chat.member_names.name(owner))}, твій реліз оцінили на #{@review.score}/10 #{emoji}"
    end

    private

    def owner_user
      user_id = ReleaseOwners.user_id(@chat, @review.release)
      User.find_by(id: user_id) if user_id
    end
  end
end
