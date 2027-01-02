module Answer where

import Foreign.C.Types (CInt (..))

foreign export ccall "readydroid_answer" answer :: CInt -> IO CInt

answer :: CInt -> IO CInt
answer n = pure (n + sum [1 .. 41] - sum [1 .. 40] + 1)
