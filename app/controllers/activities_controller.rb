# frozen_string_literal: true

# The activity feed: who changed what in the catalog.
#
# Routes: GET /activities (signed in); GET /activities/:id (signed in); DELETE /activities/:id (superadmins).
# Purpose, rights and tests of each: docs/catalog/routes.tsv.
#
# The feed is for signed-in users since 2026-12-08: on 7 Dec 2026 a scraper on 22,000 addresses requested it with
# filters (3,600 times in two hours, with 27,000 single history-item pages) and the site stopped answering in time.
class ActivitiesController < ApplicationController
  FILTERABLE_TRACKABLE_TYPES_BY_GROUP = {
    'Catalog (common)' => %w[
      Protonym
      Reference
      Taxon
      HistoryItem
    ],
    'Catalog (other)' => %w[
      Author
      AuthorName
      Institution
      Journal
      Name
      NotesPage
      ReferenceSection
    ],
    'Non-catalog' => %w[
      Comment
      Feedback
      Issue
      SiteNotice
      Tooltip
      User
      WikiPage
    ]
  }

  before_action :authenticate_user!, only: [:index, :show]
  before_action :ensure_user_is_developer, only: :destroy

  def index
    @activities = unpaginated_activities.most_recent_first.includes(:user).paginate(page: params[:page])
  end

  def show
    @activity = find_activity

    page = @activity.pagination_page(unpaginated_activities)
    @activities = unpaginated_activities.most_recent_first.includes(:user).paginate(page: page)

    render :index
  end

  def destroy
    activity = find_activity
    activity.destroy!

    redirect_back_or_to(root_path, notice: "Activity item ##{activity.id} was successfully deleted.")
  end

  private

    def find_activity
      Activity.find(params.expect(:id))
    end

    def unpaginated_activities
      activities = Activity.filter_where(filter_params)
      activities = activities.non_automated_edits unless params[:show_automated_edits]
      activities
    end

    def filter_params
      params.permit(:event, :trackable_type, :trackable_id, :user_id)
    end
end
