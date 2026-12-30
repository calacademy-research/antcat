# frozen_string_literal: true

require 'rails_helper'

describe "AntwebFormatter::CitationLink" do
  let(:reference) { create :article_reference, :with_doi, author_string: 'Latreille, P. A.', year: 1809 }

  it "links the reference, gives the pages, and links the PDF" do
    allow(reference).to receive_messages(downloadable?: true, routed_url: 'https://example.com/doc.pdf')

    html = AntwebFormatter::CitationLink[reference, '40, 41 & 42']
    expect(html).to be_html_safe
    expect(html).to include %(href="https://antcat.org/references/#{reference.id}">Latreille, 1809</a>: 40, 41 &amp; 42 <a)
    expect(html).to end_with %(href="https://example.com/doc.pdf">PDF</a>)
    expect(html).not_to include 'doi.org'
  end

  it "links the DOI when AntCat has no PDF" do
    expect(AntwebFormatter::CitationLink[reference, '40']).to end_with %(href="https://doi.org/#{reference.doi}">#{reference.doi}</a>)
  end

  it "ends with the pages when there is neither" do
    expect(AntwebFormatter::CitationLink[create(:any_reference), '40']).to end_with '</a>: 40'
  end

  it "has no colon without pages" do
    [nil, ''].each { |pages| expect(AntwebFormatter::CitationLink[create(:any_reference), pages]).to end_with '</a>' }
  end
end
