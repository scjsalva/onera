# frozen_string_literal: true

# The app's one icon set, shared with the Vue components through the same
# JSON file, so a button looks the same whichever side drew it.
module IconsHelper
  ICONS = JSON.parse(Rails.root.join("app/javascript/src/lib/icons.json").read).freeze

  def icon_tag(name, size: "icon-md")
    tag.svg(class: size, fill: "none", stroke: "currentColor", "stroke-width": 2, viewBox: "0 0 24 24", "aria-hidden": true) do
      tag.path(d: ICONS.fetch(name.to_s), "stroke-linecap": "round", "stroke-linejoin": "round")
    end
  end

  def icon_label(name, text) = safe_join([ icon_tag(name), text ])
end
