# frozen_string_literal: true

# Only the web server keeps itself awake: not the console, migrations, tests
# or rake tasks, which load the same application.
Rails.application.config.after_initialize do
  KeepAlive.start if defined?(Rails::Server) && !Rails.env.test?
end
