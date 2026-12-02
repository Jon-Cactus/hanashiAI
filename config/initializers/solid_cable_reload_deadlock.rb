# Backport of rails/solid_cable#103 (merged 2026-11-22; solid_cable 4.1.0, the latest release, doesn't have it).
#
# In development a code reload restarts Action Cable while holding Rails' reload lock, and Solid Cable's
# shutdown then waits for its writer thread, which needs that same lock to write a pending broadcast.
# Each waits for the other forever. In the Solid Queue worker every job then stops: the practice chat
# never gets its first line, mission titles and place phrases never arrive, until bin/dev is restarted.
#
# This stops the writer without waiting for it, as the upstream fix does: a closed queue still hands the
# writer what it holds, so broadcasts accepted before the reload are written once the reload is over.
# Production and test never reload code, so only development needs it. It turns itself off once
# solid_cable ships the fix (BatchedBroadcaster#shutdown takes `wait:`); delete this file then.
if Rails.application.config.enable_reloading
  require "action_cable/subscription_adapter/solid_cable"

  unless SolidCable::BatchedBroadcaster.instance_method(:shutdown).parameters.include?([:key, :wait])
    module SolidCableReloadDeadlockFix
      # ActionCable.server.restart (on every code reload) shuts the adapter down
      module Adapter
        def shutdown
          @broadcaster&.stop_without_waiting
          @listener&.shutdown
        end
      end

      module Broadcaster
        # The writer finishes what's queued, then exits; another thread tidies up after it, so the
        # reloading thread never waits on it
        def stop_without_waiting
          queue.close
          Thread.new do
            thread.join
          ensure
            background.shutdown
          end
        end
      end
    end

    ActionCable::SubscriptionAdapter::SolidCable.prepend(SolidCableReloadDeadlockFix::Adapter)
    SolidCable::BatchedBroadcaster.prepend(SolidCableReloadDeadlockFix::Broadcaster)
  end
end
