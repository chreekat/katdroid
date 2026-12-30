{-# LANGUAGE OverloadedStrings #-}

-- | Stands for a large app: it has 27,000 lines under it, of a library of
-- GHC's given as source, and runs some of them.
module App (handler) where

import Data.Text (Text)
import Data.Text qualified as Text
import Distribution.PackageDescription.Parsec (parseGenericPackageDescriptionMaybe, versionP)
import Distribution.PackageDescription.PrettyPrint (showGenericPackageDescription)
import Distribution.Types.Version (versionV)

import Handler (Handler)
import JNI (Env (..), Object (..), Value (..))
import JNI qualified

handler :: Handler
handler env' this' state event _ = state <$ case event of
    0 -> do
        view <- JNI.new env "android/widget/TextView" "(Landroid/content/Context;)V" [L (Object this')]
        content <- JNI.string env said
        JNI.run env view "setText" "(Ljava/lang/CharSequence;)V" [L content]
        JNI.run env (Object this') "setContentView" "(Landroid/view/View;)V" [L view]
        tag <- JNI.string env "katdroid"
        JNI.runStatic env "android/util/Log" "i" "(Ljava/lang/String;Ljava/lang/String;)I" [L tag, L content]
    _ -> pure ()
  where
    env = Env env'

said :: Text
said = "leaf " <> shown versionP <> " runs, center " <> shown versionV <> " runs, printed " <> shown printed
  where
    printed = length . showGenericPackageDescription <$> parseGenericPackageDescriptionMaybe
        "name: a\nversion: 1\ncabal-version: >=1.10\nlibrary\n  exposed-modules: A\n"

shown :: (Show a) => a -> Text
shown = Text.pack . show
