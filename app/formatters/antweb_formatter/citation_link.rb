# frozen_string_literal: true

# "Heterick & Shattuck, 2011: 40 PDF" for the AntWeb export: the reference linked to antcat.org, the pages, and the
# link to its PDF (its DOI when AntCat has no PDF).
module AntwebFormatter
  class CitationLink < ReferenceLink
    attr_private_initialize :reference, :pages

    def call
      safe_join([safe_join([reference_link, pages.presence].compact, ': '), document_link].compact, ' ')
    end

    private

      def document_link
        decorated_reference = reference.decorate
        decorated_reference.pdf_link || decorated_reference.doi_link
      end
  end
end
