# frozen_string_literal: true

# The edit history of a history item.
#
# Routes: GET /history_items/:history_item_id/history (signed in). Purpose, rights and tests of each:
# docs/catalog/routes.tsv.
#
# For signed-in users since 2026-12-08, with the page of a single history item (see HistoryItemsController).
module HistoryItems
  class HistoriesController < ApplicationController
    before_action :authenticate_user!

    def show
      @comparer = RevisionComparer.new(
        HistoryItem, params[:history_item_id], params[:selected_id], params[:diff_with_id]
      )
      @revision_presenter = RevisionPresenter.new(
        comparer: @comparer,
        template: "history_items/histories/compare_revision_template"
      )
    end
  end
end
