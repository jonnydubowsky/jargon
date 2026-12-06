# frozen_string_literal: true

Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  root "companion#index"
  get "library", to: "welcome#index"
  resources :readings, only: [:create]
  resources :trails, only: %i[index show create update] do
    member do
      post :save
    end
  end
  patch "prompts", to: "prompts#update", as: :prompts
  delete "prompts", to: "prompts#destroy"
  get "negative-space", to: "negative_space#index", as: :negative_space
  get "autocomplete", to: "autocomplete#index"
  resources :articles, only: [:show]
  resources :insights, only: [:show] do
    member do
      post :save
    end
  end
  resources :searches, only: %i[show update]
  resources :queries, only: [:create]
end
