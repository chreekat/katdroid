{-# LANGUAGE LambdaCase #-}

-- | Calling Java by the names of its classes and methods. A method's
-- signature is written as the class file has it: @(IZ)V@ takes an int and a
-- boolean and returns nothing.
module JNI (
    -- The constructors are for native methods, which GHC exports only if it
    -- sees that these are pointers.
    Env (..),
    Object (..),
    Value (..),
    Result,
    JavaException (..),
    new,
    call,
    callStatic,
    run,
    runStatic,
    string,
    text,
    array,
    doubles,
    fromDoubles,
    none,
    instanceOf,
    same,
    keep,
    release,
) where

import Control.Exception (Exception, throwIO)
import Control.Monad (unless, when, zipWithM_)
import Data.ByteString qualified as ByteString
import Data.ByteString.Internal qualified as ByteString (create)
import Data.ByteString.Unsafe qualified as ByteString (unsafeUseAsCString)
import Data.Int (Int32, Int64)
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Data.Text.Encoding (decodeUtf16LE, encodeUtf16LE)
import Data.Word (Word16, Word8)
import Foreign (
    Ptr,
    alloca,
    allocaArray,
    allocaBytes,
    castPtr,
    free,
    nullPtr,
    peek,
    peekArray,
    plusPtr,
    poke,
    withArrayLen,
 )
import Foreign.C (CInt (..), CString, peekCString, withCString)

-- | The Java thread that a native method was called on. Good on that thread
-- alone, until the method returns.
newtype Env = Env (Ptr ())

-- | Good until the native method that got it returns, unless it is kept.
newtype Object = Object (Ptr ())

data Value
    = I Int32
    | J Int64
    | F Float
    | D Double
    | Z Bool
    | L Object

-- | What Java threw, as it describes itself.
newtype JavaException = JavaException String
    deriving (Show)

instance Exception JavaException

-- | What a method can return.
class Result a where
    -- | What the type may start with in a signature.
    letters :: proxy a -> [Char]

    result :: Ptr () -> IO a

instance Result Bool where
    letters _ = "Z"
    result p = (/= 0) <$> peek (castPtr p :: Ptr Word8)

instance Result Int32 where
    letters _ = "I"
    result = peek . castPtr

instance Result Int64 where
    letters _ = "J"
    result = peek . castPtr

instance Result Float where
    letters _ = "F"
    result = peek . castPtr

instance Result Double where
    letters _ = "D"
    result = peek . castPtr

instance Result Object where
    letters _ = "L["
    result p = Object <$> peek (castPtr p)

foreign import ccall "readydroid_call"
    c_call :: Env -> CString -> Object -> CString -> CString -> Ptr () -> Ptr () -> IO CString

foreign import ccall "readydroid_new_string"
    c_new_string :: Env -> Ptr Word16 -> Int32 -> IO Object

foreign import ccall "readydroid_string_length"
    c_string_length :: Env -> Object -> IO Int32

foreign import ccall "readydroid_get_string"
    c_get_string :: Env -> Object -> Int32 -> Ptr Word16 -> IO ()

foreign import ccall "readydroid_new_array"
    c_new_array :: Env -> CString -> Int32 -> IO Object

foreign import ccall "readydroid_set_element"
    c_set_element :: Env -> Object -> Int32 -> Object -> IO ()

foreign import ccall "readydroid_new_doubles"
    c_new_doubles :: Env -> Ptr Double -> Int32 -> IO Object

foreign import ccall "readydroid_array_length"
    c_array_length :: Env -> Object -> IO Int32

foreign import ccall "readydroid_get_doubles"
    c_get_doubles :: Env -> Object -> Int32 -> Ptr Double -> IO ()

-- | Java's null.
none :: Object
none = Object nullPtr

foreign import ccall "readydroid_instance_of"
    c_instance_of :: Env -> Object -> CString -> IO CInt

foreign import ccall "readydroid_same"
    c_same :: Env -> Object -> Object -> IO CInt

-- | Whether the object is of the class or one that extends it, the class
-- given as @java/lang/Object@.
instanceOf :: Env -> Object -> String -> IO Bool
instanceOf env object name = do
    answer <- withCString name (c_instance_of env object)
    when (answer < 0) $ throwIO (JavaException ("no class " <> name))
    pure (answer /= 0)

-- | Whether both are the same object, which can go by several pointers.
same :: Env -> Object -> Object -> IO Bool
same env a b = (/= 0) <$> c_same env a b

-- | Makes the same object good until it is released.
foreign import ccall "readydroid_keep"
    keep :: Env -> Object -> IO Object

foreign import ccall "readydroid_release"
    release :: Env -> Object -> IO ()

-- | An object of the class, given as @java/lang/Object@.
new :: Env -> String -> String -> [Value] -> IO Object
new env name signature arguments =
    invoke env name (Object nullPtr) "<init>" signature arguments result

-- | A method whose result matters.
call :: (Result a) => Env -> Object -> String -> String -> [Value] -> IO a
call env object@(Object pointer) name signature arguments
    | pointer == nullPtr = throwIO (JavaException (name <> " called on null"))
    | otherwise = checked signature (invoke env "" object name signature arguments)

callStatic :: (Result a) => Env -> String -> String -> String -> [Value] -> IO a
callStatic env name method signature arguments =
    checked signature (invoke env name (Object nullPtr) method signature arguments)

-- | A method whose result, if any, does not matter.
run :: Env -> Object -> String -> String -> [Value] -> IO ()
run env object@(Object pointer) name signature arguments
    | pointer == nullPtr = throwIO (JavaException (name <> " called on null"))
    | otherwise = invoke env "" object name signature arguments (const (pure ()))

runStatic :: Env -> String -> String -> String -> [Value] -> IO ()
runStatic env name method signature arguments =
    invoke env name (Object nullPtr) method signature arguments (const (pure ()))

-- | Fails if the signature returns another type than the caller expects.
checked :: forall a. (Result a) => String -> ((Ptr () -> IO a) -> IO a) -> IO a
checked signature get = do
    let returned = take 1 (drop 1 (dropWhile (/= ')') signature))
    unless (returned `elem` map pure (letters (Proxy @a))) $
        throwIO (JavaException ("another result than the caller expects: " <> signature))
    get result

invoke :: Env -> String -> Object -> String -> String -> [Value] -> (Ptr () -> IO a) -> IO a
invoke env name object method signature arguments get =
    withCString name $ \name' ->
        withCString method $ \method' ->
            withCString signature $ \signature' ->
                allocaBytes (8 * max 1 (length arguments)) $ \arguments' ->
                    alloca $ \result' -> do
                        zipWithM_ (\i -> store (arguments' `plusPtr` (8 * i))) [0 ..] arguments
                        poke result' (0 :: Int64)
                        thrown <- c_call env name' object method' signature' arguments' (castPtr result')
                        unless (thrown == nullPtr) $ do
                            message <- peekCString thrown
                            free thrown
                            throwIO (JavaException message)
                        get (castPtr result')

-- | Into one of JNI's jvalue, a union of eight bytes.
store :: Ptr () -> Value -> IO ()
store p = \case
    I x -> poke (castPtr p) x
    J x -> poke (castPtr p) x
    F x -> poke (castPtr p) x
    D x -> poke (castPtr p) x
    Z x -> poke (castPtr p) (if x then 1 else 0 :: Word8)
    L (Object x) -> poke (castPtr p) x

string :: Env -> Text -> IO Object
string env content =
    ByteString.unsafeUseAsCString bytes $ \characters ->
        c_new_string env (castPtr characters) (fromIntegral (ByteString.length bytes `div` 2))
  where
    bytes = encodeUtf16LE content

text :: Env -> Object -> IO Text
text env object@(Object pointer)
    | pointer == nullPtr = throwIO (JavaException "null for a string")
    | otherwise = do
        size <- c_string_length env object
        decodeUtf16LE
            <$> ByteString.create (2 * fromIntegral size) (c_get_string env object size . castPtr)

-- | A Java @double[]@.
doubles :: Env -> [Double] -> IO Object
doubles env numbers = withArrayLen numbers (\size at -> c_new_doubles env at (fromIntegral size))

fromDoubles :: Env -> Object -> IO [Double]
fromDoubles env object@(Object pointer)
    | pointer == nullPtr = throwIO (JavaException "null for an array")
    | otherwise = do
        size <- c_array_length env object
        allocaArray (fromIntegral size) $ \at -> do
            c_get_doubles env object size at
            peekArray (fromIntegral size) at

-- | An array of objects of the class.
array :: Env -> String -> [Object] -> IO Object
array env name elements = do
    created <- withCString name $ \name' -> c_new_array env name' (fromIntegral (length elements))
    zipWithM_ (c_set_element env created) [0 ..] elements
    pure created
