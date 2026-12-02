# Visits started with "Choose this place" are missions; only those show in the mission bar.
# Visits from before the mission bar (one per place, many never reviewed) stay false, so they
# don't pop up as the mission once the current one is finished.
class AddMissionToVisits < ActiveRecord::Migration[8.1]
  def change
    add_column :visits, :mission, :boolean, default: false, null: false
  end
end
