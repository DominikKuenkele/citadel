module Citadel.Domain.AppLoginSpec (spec) where

import Citadel.Domain.AppLogin (loginRedirect)
import Test.Hspec

spec :: Spec
spec = describe "where a login's code may go" $ do
  it "goes to the desktop app's listener and the Android app's link" $ do
    loginRedirect "http://127.0.0.1:43210/callback" "abc" `shouldBe` Just "http://127.0.0.1:43210/callback?code=abc"
    loginRedirect "citadel://login" "abc" `shouldBe` Just "citadel://login?code=abc"
    loginRedirect "citadel-dev://login" "abc" `shouldBe` Just "citadel-dev://login?code=abc"

  it "goes nowhere else" $
    mapM_
      ((`shouldBe` Nothing) . (`loginRedirect` "abc"))
      [ "https://evil.example/callback",
        "http://127.0.0.1:43210/other",
        "http://127.0.0.1:/callback",
        "http://127.0.0.1:80@evil.example/callback",
        "http://127.0.0.1.evil.example:80/callback",
        "citadel://login/../other",
        ""
      ]
