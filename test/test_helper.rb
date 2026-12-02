ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "ruby_llm/test_helper" # stub_replies / tool_call: scripted AI replies, no network
# capture_turbo_stream_broadcasts: turbo-rails only adds it once Action Cable happens to load
require "turbo/broadcastable/test_helper"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    include Turbo::Broadcastable::TestHelper

    # ruby_llm's stub_replies only covers chats: this stands in for RubyLLM.transcribe (OpenAI) until the
    # block ends. reply: the transcript's text, or an exception to raise. Yields the calls' arguments.
    def stub_transcription(reply)
      calls = []
      original = RubyLLM.method(:transcribe)
      RubyLLM.define_singleton_method(:transcribe) do |audio, **options|
        calls << [audio, options]
        raise reply if reply.is_a?(Exception)

        RubyLLM::Transcription.new(text: reply, model: options[:model])
      end
      yield calls
    ensure
      RubyLLM.define_singleton_method(:transcribe, original)
    end

    # A short recording, as the listening page uploads it
    def recording_upload(content_type: "audio/webm;codecs=opus")
      Rack::Test::UploadedFile.new(file_fixture("conversation.webm"), content_type, true,
                                   original_filename: "conversation.webm")
    end
  end
end
