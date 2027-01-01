import java.lang.classfile.*;
import java.lang.classfile.attribute.*;
import java.lang.reflect.AccessFlag;
import java.util.*;
import java.util.jar.JarFile;

/// Compares two jars by what they offer to code compiled against them, and
/// prints what only one of them has: `-` for the first, `+` for the second.
/// Fails if it prints anything.
///
/// Where one jar declares a method again in a subclass and the other leaves
/// it to be inherited, what is inherited is compared. The names of
/// parameters, how a method is implemented and whether a method of a final
/// class is final make no difference. `finalize` counts where it is declared,
/// as R8 may skip the constructor of an unused object that has none.
///
/// usage: java CompareApi.java JAR JAR
class CompareApi {
    /// What a caller can tell about a class, and about each of its members
    /// by name and descriptor. The class's own facts are under "".
    record Type(List<String> parents, Map<String, Set<String>> facts) {}

    static final Set<AccessFlag> GENERATED = Set.of(AccessFlag.SYNTHETIC, AccessFlag.BRIDGE);
    static final Set<AccessFlag> IMPLEMENTATION =
        Set.of(AccessFlag.SUPER, AccessFlag.SYNCHRONIZED, AccessFlag.NATIVE, AccessFlag.STRICT);

    public static void main(String[] arguments) throws Exception {
        var first = read(arguments[0]);
        var second = read(arguments[1]);
        var differences = new ArrayList<String>();
        only(first, second, "- ", differences);
        only(second, first, "+ ", differences);
        differences.sort(Comparator.comparing((String line) -> line.substring(2)));
        differences.forEach(System.out::println);
        System.err.println(first.size() + " and " + second.size() + " classes, "
            + differences.size() + " differences");
        System.exit(differences.isEmpty() ? 0 : 1);
    }

    static void only(Map<String, Type> these, Map<String, Type> those, String mark, List<String> out) {
        these.forEach((name, type) -> {
            var other = those.get(name);
            if (other == null) {
                out.add(mark + name);
                return;
            }
            type.facts().forEach((member, facts) -> {
                var others = other.facts().get(member);
                boolean inherited = others == null;
                if (inherited) others = inherited(those, name, member);
                if (others == null) {
                    out.add(mark + name + " " + member);
                    return;
                }
                for (var fact : facts) {
                    if (others.contains(fact)) continue;
                    String how = !inherited ? "" : contradicts(fact, others) ? " (inherited, to the contrary)" : " (inherited)";
                    out.add(mark + name + " " + member + how + " " + fact);
                }
            });
        });
    }

    /// Whether the fact says that something may be null, and one of the
    /// others that it may not, or the other way around.
    static boolean contradicts(String fact, Set<String> others) {
        String contrary = fact.contains("Nullable;") ? fact.replace("Nullable;", "NonNull;")
            : fact.replace("NonNull;", "Nullable;");
        return !contrary.equals(fact)
            && others.stream().map(CompareApi::lasting).anyMatch(lasting(contrary)::equals);
    }

    /// An annotation of null without how recent it is.
    static String lasting(String fact) {
        return fact.replace("androidx/annotation/Recently", "android/annotation/");
    }

    /// What the class gets from its nearest parent that has the method; a
    /// superclass's comes before an interface's, as in a call. Null if no
    /// parent has it.
    static Set<String> inherited(Map<String, Type> types, String name, String member) {
        if (!member.contains("(") || member.startsWith("<init>") || member.equals("finalize()V")) return null;
        for (var parent : types.get(name).parents()) {
            var type = types.get(parent);
            if (type == null) continue;
            var facts = type.facts().get(member);
            if (facts == null) facts = inherited(types, parent, member);
            if (facts != null) return facts;
        }
        return null;
    }

    /// The classes of a jar that code outside their package can name.
    static Map<String, Type> read(String path) throws Exception {
        var types = new TreeMap<String, Type>();
        try (var jar = new JarFile(path)) {
            for (var entry : Collections.list(jar.entries())) {
                if (!entry.getName().endsWith(".class")) continue;
                var model = ClassFile.of().parse(jar.getInputStream(entry).readAllBytes());
                var flags = flags(model);
                if (visible(flags)) types.put(model.thisClass().asInternalName(), type(model, flags));
            }
        }
        return types;
    }

    /// An inner class's own modifiers, such as static and protected, are in
    /// its entry in the InnerClasses attribute.
    static Set<AccessFlag> flags(ClassModel model) {
        return model.findAttribute(Attributes.innerClasses()).stream()
            .flatMap(attribute -> attribute.classes().stream())
            .filter(inner -> inner.innerClass().equals(model.thisClass()))
            .map(InnerClassInfo::flags)
            .findFirst()
            .orElse(model.flags().flags());
    }

    static Type type(ClassModel model, Set<AccessFlag> flags) {
        var parents = new ArrayList<String>();
        // An interface's superclass is Object, which it inherits nothing from.
        if (!flags.contains(AccessFlag.INTERFACE))
            model.superclass().ifPresent(parent -> parents.add(parent.asInternalName()));
        model.interfaces().forEach(parent -> parents.add(parent.asInternalName()));

        var facts = new TreeMap<String, Set<String>>();
        var own = facts(flags, model);
        parents.forEach(parent -> own.add("extends " + parent));
        facts.put("", own);
        for (var field : model.fields()) {
            if (!visible(field.flags().flags())) continue;
            var known = facts(field.flags().flags(), field);
            field.findAttribute(Attributes.constantValue())
                .ifPresent(value -> known.add("= " + printable(value.constant().constantValue())));
            facts.put(field.fieldName() + ":" + field.fieldType(), known);
        }
        for (var method : model.methods()) {
            if (!visible(method.flags().flags())) continue;
            var known = facts(method.flags().flags(), method);
            if (flags.contains(AccessFlag.FINAL)) known.remove("final");
            method.findAttribute(Attributes.exceptions()).ifPresent(thrown ->
                thrown.exceptions().forEach(exception -> known.add("throws " + exception.asInternalName())));
            method.findAttribute(Attributes.annotationDefault())
                .ifPresent(value -> known.add("default " + show(value.defaultValue())));
            method.findAttribute(Attributes.runtimeInvisibleParameterAnnotations()).ifPresent(attribute -> {
                var parameters = attribute.parameterAnnotations();
                for (int i = 0; i < parameters.size(); i++)
                    for (var annotation : parameters.get(i))
                        known.add("parameter " + (i + 1) + " " + show(annotation));
            });
            facts.put(method.methodName().stringValue() + method.methodType(), known);
        }
        return new Type(parents, facts);
    }

    static boolean visible(Set<AccessFlag> flags) {
        return Collections.disjoint(flags, GENERATED)
            && (flags.contains(AccessFlag.PUBLIC) || flags.contains(AccessFlag.PROTECTED));
    }

    static Set<String> facts(Set<AccessFlag> flags, AttributedElement element) {
        var facts = new TreeSet<String>();
        for (var flag : flags)
            if (!IMPLEMENTATION.contains(flag)) facts.add(flag.name().toLowerCase(Locale.ROOT));
        element.findAttribute(Attributes.signature())
            .ifPresent(attribute -> facts.add("generic " + attribute.signature()));
        element.findAttribute(Attributes.deprecated()).ifPresent(attribute -> facts.add("deprecated"));
        element.findAttribute(Attributes.runtimeVisibleAnnotations())
            .ifPresent(attribute -> attribute.annotations().forEach(a -> facts.add(show(a))));
        element.findAttribute(Attributes.runtimeInvisibleAnnotations())
            .ifPresent(attribute -> attribute.annotations().forEach(a -> facts.add(show(a))));
        return facts;
    }

    static String show(Annotation annotation) {
        return "@" + annotation.className() + annotation.elements().stream()
            .map(element -> element.name() + "=" + show(element.value())).toList();
    }

    static String show(AnnotationValue value) {
        return switch (value) {
            case AnnotationValue.OfConstant constant -> printable(constant.resolvedValue());
            case AnnotationValue.OfEnum constant -> constant.constantName().stringValue();
            case AnnotationValue.OfClass type -> type.className().stringValue();
            case AnnotationValue.OfArray array -> array.values().stream().map(CompareApi::show).toList().toString();
            case AnnotationValue.OfAnnotation nested -> show(nested.annotation());
        };
    }

    static String printable(Object constant) {
        var shown = new StringBuilder();
        constant.toString().chars().forEach(c ->
            shown.append(c >= ' ' && c < 127 ? Character.toString(c) : String.format("\\u%04x", c)));
        return shown.toString();
    }
}
