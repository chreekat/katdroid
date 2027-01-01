import java.io.IOException;
import java.lang.classfile.ClassFile;
import java.lang.classfile.ClassModel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.Map;
import java.util.TreeSet;
import java.util.stream.Stream;

/// Prints framework.aidl: what of Android's API an .aidl file can import,
/// which is its classes that are Parcelable and its interfaces that are
/// IInterface. AOSP's `sdkparcelables` does the same.
///
/// usage: java Parcelables.java DIRECTORY_OF_CLASSES
class Parcelables {
    static final Map<String, ClassModel> classes = new HashMap<>();

    public static void main(String[] arguments) throws IOException {
        try (Stream<Path> files = Files.walk(Path.of(arguments[0]))) {
            for (Path file : (Iterable<Path>) files.filter(f -> f.toString().endsWith(".class"))::iterator) {
                ClassModel model = ClassFile.of().parse(file);
                classes.put(model.thisClass().asInternalName(), model);
            }
        }
        var lines = new TreeSet<String>();
        for (String name : classes.keySet()) {
            String inAidl = name.replace('/', '.').replace('$', '.');
            if (is(name, "android/os/Parcelable")) lines.add("parcelable " + inAidl + ";");
            else if (is(name, "android/os/IInterface")) lines.add("interface " + inAidl + ";");
        }
        lines.forEach(System.out::println);
    }

    /// Whether a class is, by way of any other, a proper subtype of another.
    static boolean is(String name, String wanted) {
        ClassModel model = classes.get(name);
        if (model == null) return false;
        return Stream.concat(model.superclass().stream(), model.interfaces().stream())
            .map(parent -> parent.asInternalName())
            .anyMatch(parent -> parent.equals(wanted) || is(parent, wanted));
    }
}
