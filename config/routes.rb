Rails.application.routes.draw do
  devise_for :users
  root to: "pages#home"

  resources :places, only: [:index, :show] do
    member do
      post :speak
      get :study, to: "study#place" # "Practise these": a warm-up drill of the place's study cards
    end
    resources :visits, only: [:create]
  end

  # index: the visit history; destroy: "Swap place" on the mission page
  resources :visits, only: [:index, :show, :update, :destroy] do
    resources :messages, only: [:create]
    resources :phrases, only: [:create]         # "Add" on a phrase the feedback suggests studying
    resources :review_messages, only: [:create] # post-visit "what did you hear?" AI chat
    resource :mission_phrases, only: [:update]  # "Update my phrases" on the mission's place page
    resource :recording, only: [:create]        # the listening page's record button: stop -> review
    resource :feedback, only: [:create]         # "Try again" / "Get feedback" on the AI's feedback
    resources :practice_phrases, only: [:create] # "+" on a practice chat bubble: add it to the mission
    member do
      get :mission  # the mission bar opened up, while getting ready
      get :review   # the AI's feedback and the review, one page
      patch :ready  # "I'm ready!": practice page -> listening page
      patch :complete # "Finish without recording": listening page -> review
      post :wish    # "Something else?" on the practice page
    end
  end

  # Fixing or removing a phrase on the study list (from the visit details or a flashcard)
  resources :phrases, only: [:edit, :update, :destroy]

  # Spaced-repetition flashcards of the phrases added on reviews
  get "study", to: "study#show", as: :study
  patch "study/:id", to: "study#update", as: :study_card
end
