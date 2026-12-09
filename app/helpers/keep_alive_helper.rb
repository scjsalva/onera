# frozen_string_literal: true

module KeepAliveHelper
  def keep_alive_moment(time) = time.strftime("%a %-d %b, %-l:%M %p")

  # "Thu 10 Dec, 8:00 AM – 11:00 PM" within a day, both dates otherwise.
  def keep_alive_span(window)
    finish = window.ends_at.to_date == window.starts_at.to_date ? window.ends_at.strftime("%-l:%M %p") : keep_alive_moment(window.ends_at)
    "#{keep_alive_moment(window.starts_at)} – #{finish}"
  end
end
