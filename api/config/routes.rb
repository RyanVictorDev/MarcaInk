Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  namespace :api do
    namespace :v1 do
      post "auth/register", to: "auth#register"
      post "auth/login", to: "auth#login"
      post "auth/login/studio", to: "auth#choose_studio"
      post "auth/password/forgot", to: "passwords#forgot"
      get "auth/password/reset", to: "passwords#show"
      post "auth/password/reset", to: "passwords#update"
      get "auth/me", to: "auth#me"

      resource :dashboard, only: [ :show ], controller: "dashboard"
      resource :report, only: [ :show ], controller: "reports" do
        post :review
      end
      resource :studio, only: [ :show, :update ]
      resource :schedule, only: [ :show, :update ], controller: "schedule"
      resources :closed_days, only: [ :create, :destroy ]
      resources :services, except: [ :show ]
      resources :artists, only: [ :index, :create, :update, :destroy ]
      resources :clients, only: [ :index ]
      resources :appointments, only: [ :index, :show, :create, :update ] do
        resources :payments, only: [ :create, :update, :destroy ]
      end
      resources :notifications, only: [ :index ] do
        collection do
          post :read_all
        end
        member do
          post :read
        end
      end
      get "billing", to: "billing#show"
      post "billing/checkout", to: "billing#checkout"
      post "billing/cancel", to: "billing#cancel"

      namespace :public do
        get "studios/:slug", to: "studios#show"
        get "studios/:slug/slots", to: "studios#slots"
        post "studios/:slug/book", to: "studios#book"
        get "bookings/cancel/:token", to: "studios#cancellation"
        get "bookings/calendar/:token", to: "calendars#show"
        post "bookings/cancel/:token", to: "studios#cancel"
        post "studios/:slug/access", to: "customer_access#request_code"
        post "studios/:slug/access/verify", to: "customer_access#verify"
        get "studios/:slug/my-appointments", to: "customer_access#appointments"
      end
    end
  end

  namespace :webhooks do
    post "abacate", to: "abacate#create"
  end
end
