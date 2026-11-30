class TtsCacheJob < ApplicationJob
  queue_as :default

  def perform(text)
    GeminiTtsService.cached_audio(text)
  end
end
