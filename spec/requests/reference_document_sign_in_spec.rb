# frozen_string_literal: true

require 'rails_helper'

describe "Who can open a reference PDF" do
  let(:this_year) { Date.current.year }
  let(:path) { "/documents/#{document.id}/test_pdf.pdf" }

  def create_document year:, access: 'by_age', type: :book_reference
    create :reference_document, :with_file, access: access, reference: create(type, year: year)
  end

  def expect_the_file
    expect(response).to have_http_status :found
    expect(URI.parse(response.location).host).to end_with 'amazonaws.com'
  end

  def expect_the_sign_in_page
    expect(response).to redirect_to new_user_session_path
    expect(response.location).not_to include 'amazonaws.com'
  end

  context "when a book is less than 70 years old" do
    let!(:document) { create_document year: this_year - 69 }

    it "asks a visitor to sign in, says that an account is free, and then opens the file" do
      user = create :user

      get path
      expect_the_sign_in_page
      follow_redirect!
      expect(response.body).to include "An account is free"
      expect(response.body).to include new_user_registration_path

      post user_session_path, params: { user: { email: user.email, password: user.password } }
      expect(URI.parse(response.location).path).to eq path
      follow_redirect!
      expect_the_file
    end

    it "opens for a signed-in user without any special role" do
      sign_in create(:user)
      get path
      expect_the_file
    end

    it "is not kept by browsers or proxies, whoever asks" do
      get path
      expect(response.headers['Cache-Control']).to include 'no-store'

      sign_in create(:user)
      get path
      expect(response.headers['Cache-Control']).to include 'no-store'
    end
  end

  it "is open to a visitor for a journal article, however new" do
    document = create_document year: this_year, type: :article_reference
    get "/documents/#{document.id}/test_pdf.pdf"
    expect_the_file
  end

  it "asks a visitor to sign in for a new chapter" do
    document = create_document year: this_year, type: :nested_reference
    get "/documents/#{document.id}/test_pdf.pdf"
    expect_the_sign_in_page
  end

  it "asks a visitor to sign in for a journal article marked always sign-in" do
    document = create_document year: this_year, access: 'always_sign_in', type: :article_reference
    get "/documents/#{document.id}/test_pdf.pdf"
    expect_the_sign_in_page
  end

  it "is open to a visitor from 70 years after publication" do
    document = create_document year: this_year - 70
    get "/documents/#{document.id}/test_pdf.pdf"
    expect_the_file
  end

  it "is open to a visitor when marked always free, however new" do
    document = create_document year: this_year, access: 'always_free'
    get "/documents/#{document.id}/test_pdf.pdf"
    expect_the_file
  end

  it "asks a visitor to sign in when marked always sign-in, however old" do
    document = create_document year: this_year - 150, access: 'always_sign_in'
    get "/documents/#{document.id}/test_pdf.pdf"
    expect_the_sign_in_page
  end

  it "stays open to a visitor for a link to another site" do
    document = create :reference_document, :with_deprecated_url, reference: create(:any_reference, year: this_year)
    get "/documents/#{document.id}/document.pdf"
    expect(response).to redirect_to 'http://localhost/document.pdf'
  end
end
