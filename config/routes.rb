Rails.application.routes.draw do
  root "dashboard#show"

  # Sign in and out only - accounts are created from inside the app, and
  # password recovery is by offline code rather than email.
  devise_for :users,
             skip: %i[registrations passwords],
             path: "",
             path_names: { sign_in: "sign-in", sign_out: "sign-out" },
             controllers: { sessions: "sessions" }

  # Forgotten password, redeemed with one of the codes from your profile.
  get  "recover", to: "recoveries#new",    as: :recovery
  post "recover", to: "recoveries#create"

  resource :password, only: %i[edit update], controller: "passwords"
  resource :recovery_codes, only: %i[show create], controller: "recovery_codes"

  # Accounts are created only by accepting an invite link.
  # Tokenless: the first account on a deployment that has none. Declared first
  # so "join" is not swallowed by the token segment.
  # Served by the app rather than from public/, so the cache headers are ours.
  # The worker must sit at the root or its scope will not cover the app.
  get "service-worker.js", to: "pwa#service_worker", as: :pwa_service_worker
  get "manifest.json",     to: "pwa#manifest",       as: :pwa_manifest

  get  "join",        to: "signups#new",    as: :first_signup
  post "join",        to: "signups#create"
  get  "join/:token", to: "signups#new",    as: :signup
  post "join/:token", to: "signups#create"

  resources :invitations, only: %i[index create]

  resource  :profile, only: %i[show edit update destroy]
  resource  :email,   only: %i[edit update], controller: "emails"
  resource  :avatar,  only: :update, controller: "avatars" do
    patch :shuffle, on: :member
  end
  resources :people,  only: :index
  resources :receipts, only: :show
  resources :reminders, only: %i[index create]
  resources :budgets
  resources :friendships, only: %i[create destroy] do
    member { patch :accept }
  end

  # Expenses live at the top level whether or not they belong to a group -
  # expense[group_id] decides, and a blank one means a personal expense.
  resources :expenses do
    member do
      patch :void
      patch :restore
      patch :hold
      patch :release
      patch :budgets
      patch :budget_exclusion
    end
  end

  resources :notifications, only: %i[index update] do
    collection { patch :read_all }
  end

  # Payments between two friends outside any group. Group payments are nested
  # under their group below.
  resources :settlements, only: %i[index show new create edit update] do
    member { patch :void }
  end
  resources :payment_proofs, only: %i[show create destroy]

  get "balances", to: "balances#index"
  get "activity", to: "activity#index"
  get "insights", to: "insights#show"

  resources :groups do
    resources :memberships, only: %i[index create destroy]
    resource :fund, only: %i[new create edit update]
    resource :budget, only: %i[show new create edit update destroy], controller: "group_budgets" do
      patch :amount
    end
    resources :withdrawals, only: %i[new create destroy]
    resources :fund_fees, only: %i[new create destroy] do
      collection { post :share_out }
    end
    resources :settlements, only: %i[index show new create edit update] do
      member { patch :void }
    end

    member do
      get :expenses, as: :expenses_for
      get :balances, as: :balances_for
      get :activity, as: :activity_for
      patch :archive
      patch :restore
    end

    resource :settle_up, only: %i[show create], controller: "settle_ups"
    resources :receipts, only: :show
  end

  # Server-authoritative previews for the Vue expense form. The client never
  # computes a figure that gets persisted; it asks Rails what the split and
  # the conversion would be, and Rails recalculates again on submit.
  namespace :api do
    post "split_previews", to: "split_previews#create"
    get  "conversions",    to: "conversions#show"
    get  "range_dues",     to: "range_dues#show"
  end

  # Only the admin account reaches these; anyone else gets a 404.
  namespace :admin do
    root "dashboard#show"
    get "users", to: "dashboard#users"
    get "keep-alive", to: "dashboard#keep_alive", as: :keep_alive
    patch "keep-alive/switch", to: "keep_alive_windows#switch", as: :keep_alive_switch
    resources :keep_alive_windows, path: "keep-alive/windows", only: %i[create destroy]
    post "exchange-rates/refresh", to: "exchange_rates#refresh", as: :refresh_exchange_rates
    resources :users, only: :show do
      member do
        patch :access
        post :anonymize
      end
    end
  end

  get "up", to: "health#show", as: :rails_health_check
end
