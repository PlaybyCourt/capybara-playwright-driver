# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'reading elements' do
  before do
    visit 'about:blank'
    page.driver.with_playwright_page { |playwright_page| playwright_page.content = html }
  end

  let(:html) do
    <<~HTML
      <ul>
        <li>one</li>
        <li style="display: none">two</li>
        <li style="visibility: hidden">three <b style="visibility: visible">four</b></li>
        <li><i style="opacity: 0">five</i>six</li>
      </ul>
      <details><summary>seven</summary><p>eight</p></details>
      <textarea>nine</textarea>
    HTML
  end

  def messages_of
    messages = []
    allow_any_instance_of(::Playwright::Channel).to receive(:send_message_to_server).and_wrap_original do |original, *args|
      messages << args.first
      original.call(*args)
    end
    yield
    messages
  end

  it 'learns in one message which of the elements it found are visible' do
    found = nil
    messages = messages_of { found = page.all('li, b, i, summary, p, textarea', minimum: 1).map(&:tag_name) }

    expect(found).to eq(%w[li b li summary textarea])
    expect(messages.count('querySelectorAll')).to eq(1)
    expect(messages).not_to include('isEnabled')
    expect(messages.count('evaluateExpression')).to eq(1 + found.size) # the visibility, then the tag names
  end

  it 'finds the hidden elements when asked for them' do
    expect(page.all('li', visible: :hidden).map { |li| li.text(:all) }).to eq(['two', 'three four'])
    expect(page.all('li', visible: :all).size).to eq(4)
  end

  it 'reads the text of an element in one message' do
    item = page.find('ul')
    text = nil
    messages = messages_of { text = item.text }

    expect(text).to eq("one\nfour\nfivesix")
    expect(messages).to eq(['evaluateExpression'])
  end

  it 'reports an element that left the page, whatever is read from it' do
    item = page.first('li').native
    node = page.first('li').base
    page.execute_script("document.querySelector('ul').remove()")

    expect(item).to be_a(::Playwright::ElementHandle)
    [
      -> { node.visible? }, -> { node.visible_text }, -> { node.all_text }, -> { node[:class] },
      -> { node.find_css('b') }, -> { node.find_xpath('./b', uses_visibility: true) }
    ].each { |read| expect(&read).to raise_error(Capybara::Playwright::Node::StaleReferenceError) }
  end

  it 'reports an element of a page that was left' do
    node = page.first('li').base
    visit 'about:blank?second'

    expect { node.visible? }.to raise_error(Capybara::Playwright::Node::StaleReferenceError)
    expect { node.find_css('b', uses_visibility: true) }.to raise_error(Capybara::Playwright::Node::StaleReferenceError)
  end
end
