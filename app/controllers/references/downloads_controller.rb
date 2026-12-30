# frozen_string_literal: true

# Download of a reference document (PDF). A PDF that is not free for everyone (`ReferenceDocument#free_for_everyone?`;
# Brian Fisher, 2026-12-27) needs a signed-in user of any role: a visitor gets the sign-in page, then the file.
#
# Routes: GET /documents/:id/:file_name (anyone, or signed-in users when the PDF is not free). Purpose, rights and
# tests of each: docs/catalog/routes.tsv.
module References
  class DownloadsController < ApplicationController
    SIGN_IN_MESSAGE = "This PDF is available to signed-in users. An account is free: sign in, or use “Join AntCat!” below."

    def show
      no_store # The answer depends on who asks, and holds a signed link: browsers and Cloudflare must not keep it.
      reference_document = find_reference_document
      return ask_to_sign_in unless user_signed_in? || reference_document.free_for_everyone?

      url = reference_document.actual_url
      return head :not_found unless url

      redirect_to url, allow_other_host: true
    rescue References::DocumentStorage::NotConfigured
      render plain: "This document is not available on this server (file storage is not configured).",
        status: :service_unavailable
    end

    private

      def ask_to_sign_in
        store_location_for(:user, request.fullpath)
        redirect_to new_user_session_path, alert: SIGN_IN_MESSAGE
      end

      def find_reference_document
        ReferenceDocument.find(params.expect(:id))
      end
  end
end
