require "test_helper"

class MissionTitleGeneratorTest < ActiveSupport::TestCase
  include RubyLLM::TestHelper

  setup { @visit = users(:newcomer).start_mission!(places(:cafe)) }

  test "returns the AI's mission line, without quotes or a full stop" do
    stub_replies({ mission: " \"Order a latte to go.\" " }.to_json)
    assert_equal "Order a latte to go", MissionTitleGenerator.call(@visit)
  end

  test "a line too long or empty is dropped" do
    stub_replies({ mission: "Order #{'a very ' * 20}long drink" }.to_json)
    assert_nil MissionTitleGenerator.call(@visit)

    stub_replies({ mission: "  " }.to_json)
    assert_nil MissionTitleGenerator.call(@visit)
  end

  test "an API failure or a malformed answer gives nil" do
    stub_replies RubyLLM::ServerError.new("down")
    assert_nil MissionTitleGenerator.call(@visit)

    stub_replies({ title: "Wrong key" }.to_json)
    assert_nil MissionTitleGenerator.call(@visit)
  end
end
