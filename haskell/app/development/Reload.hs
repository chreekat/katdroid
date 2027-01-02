-- | Interpreted: what ghcid runs after each successful reload.
module Reload (reload) where

import Foreign (StablePtr, newStablePtr)

import App (handler)
import Application (Handler)

foreign import ccall "readydroid_install"
    install :: StablePtr Handler -> IO ()

-- | Has the running app close down as the code before would, and start again
-- with the code just loaded.
reload :: IO ()
reload = install =<< newStablePtr handler
