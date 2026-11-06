#!/usr/bin/env python3
"""Generate the single application target; local modules and a pinned SQLite dependency."""
from pathlib import Path
import hashlib
import json

ROOT = Path(__file__).resolve().parents[1]
objects = {}


def add(label, isa, **values):
    key = hashlib.sha256(label.encode()).hexdigest()[:24].upper()
    objects[key] = dict(isa=isa, **values)
    return key


def file(path, kind):
    return add(path, 'PBXFileReference', path=path, sourceTree='<group>', lastKnownFileType=kind)


def build(ref):
    return add('build-' + ref, 'PBXBuildFile', fileRef=ref)


def phase(label, isa, files, **values):
    return add(label, isa, buildActionMask=2147483647, files=files,
               runOnlyForDeploymentPostprocessing=0, **values)


refs, sources, resources, frameworks = [], [], [], []
for path in sorted((ROOT / 'Source/Mac').rglob('*')):
    if not path.is_file() or path.suffix not in {'.swift', '.mm', '.h', '.pch'}:
        continue
    name = path.relative_to(ROOT).as_posix()
    kind = {'.swift': 'sourcecode.swift', '.mm': 'sourcecode.cpp.objcpp',
            '.h': 'sourcecode.c.h', '.pch': 'sourcecode.c.h'}[path.suffix]
    ref = file(name, kind)
    refs.append(ref)
    if path.suffix in {'.swift', '.mm'}:
        sources.append(build(ref))

for name, locales, kind in [('MainMenu.xib', ['Base', 'zh-Hant'], 'file.xib'),
                            ('InfoPlist.strings', ['en', 'zh-Hant'], 'text.plist.strings'),
                            ('Localizable.strings', ['en', 'zh-Hant'], 'text.plist.strings')]:
    children = [add(f'{locale}-{name}', 'PBXFileReference', name=locale,
                    path=f'Source/Mac/{locale}.lproj/{name}', sourceTree='<group>',
                    lastKnownFileType=kind) for locale in locales]
    ref = add(name, 'PBXVariantGroup', name=name, children=children, sourceTree='<group>')
    refs.append(ref)
    resources.append(build(ref))
for name, kind in [('Source/Mac/preferences.xib', 'file.xib'),
                   ('Images/OpenVanilla.xcassets', 'folder.assetcatalog'),
                   ('Images/Array30-InputMenu.tiff', 'image.tiff'),
                   ('Images/Array30-InputMenu@2x.tiff', 'image.tiff'),
                   ('Usage.html', 'text.html'), ('ThirdPartyNotices.txt', 'text')]:
    ref = file(name, kind)
    refs.append(ref)
    resources.append(build(ref))

for name in ['Cocoa', 'Carbon', 'InputMethodKit']:
    ref = add(name, 'PBXFileReference', name=name + '.framework',
              path=f'System/Library/Frameworks/{name}.framework',
              sourceTree='SDKROOT', lastKnownFileType='wrapper.framework')
    refs.append(ref)
    frameworks.append(build(ref))

packages, products = [], []
for name in ['OpenVanilla', 'CandidateUI', 'TooltipUI', 'InputSourceHelper']:
    package = add('package-' + name, 'XCLocalSwiftPackageReference', relativePath='Packages/' + name)
    product = add('product-' + name, 'XCSwiftPackageProductDependency', package=package, productName=name)
    packages.append(package)
    products.append(product)
    frameworks.append(add('link-' + name, 'PBXBuildFile', productRef=product))

phases = [phase('sources', 'PBXSourcesBuildPhase', sources),
          phase('frameworks', 'PBXFrameworksBuildPhase', frameworks),
          phase('resources', 'PBXResourcesBuildPhase', resources)]
for category, names in [('Array', ['array30.cin', 'array-shortcode.cin', 'array-special.cin', 'array-phrase.cin']),
                        ('AssociatedPhrases', ['associated-phrases.cin']),
                        ('LookupData', ['phonetic.cin', 'PhoneticNotice.txt', 'PhoneticSources.json'])]:
    files = []
    for name in names:
        ref = file('DataTables/' + name, 'text')
        refs.append(ref)
        files.append(build(ref))
    phases.append(phase('copy-' + category, 'PBXCopyFilesBuildPhase', files,
                        dstPath='DataTables/' + category, dstSubfolderSpec=7, name='Copy ' + category))

project_configs, target_configs = [], []
for config in ['Debug', 'Release']:
    project_configs.append(add('project-' + config, 'XCBuildConfiguration', name=config, buildSettings={
        'SDKROOT': 'macosx', 'MACOSX_DEPLOYMENT_TARGET': '12.0', 'CLANG_ENABLE_MODULES': 'YES',
        'CLANG_CXX_LANGUAGE_STANDARD': 'c++11', 'CLANG_CXX_LIBRARY': 'libc++',
        'SWIFT_VERSION': '5.0', 'CLANG_ENABLE_OBJC_ARC': 'YES', 'ENABLE_USER_SCRIPT_SANDBOXING': 'YES',
    }))
    target_configs.append(add('target-' + config, 'XCBuildConfiguration', name=config, buildSettings={
        'PRODUCT_NAME': 'Array30RustTrial', 'PRODUCT_MODULE_NAME': 'OpenVanilla',
        'PRODUCT_BUNDLE_IDENTIFIER': 'local.array30.inputmethod.RustTrial',
        'INFOPLIST_FILE': 'Source/Mac/OpenVanilla-Info.plist',
        'SWIFT_OBJC_BRIDGING_HEADER': 'Source/Mac/OpenVanilla-Bridging-Header.h',
        'GCC_PREFIX_HEADER': 'Source/Mac/OpenVanilla-Prefix.pch', 'GCC_PRECOMPILE_PREFIX_HEADER': 'YES',
        'SWIFT_OBJC_INTEROP_MODE': 'objcxx', 'CLANG_ENABLE_OBJC_WEAK': 'YES',
        'OTHER_CPLUSPLUSFLAGS': ['$(inherited)', '-fcxx-modules', '-fmodules'],
        'LD_RUNPATH_SEARCH_PATHS': ['$(inherited)', '@executable_path/../Frameworks'],
        'ASSETCATALOG_COMPILER_APPICON_NAME': 'AppIcon', 'COMBINE_HIDPI_IMAGES': 'YES',
        'CODE_SIGN_IDENTITY': '-', 'CODE_SIGN_STYLE': 'Manual', 'DEAD_CODE_STRIPPING': 'YES',
        'SWIFT_OPTIMIZATION_LEVEL': '-Onone' if config == 'Debug' else '-O',
        'ARCHS': 'arm64', 'SUPPORTED_PLATFORMS': 'macosx', 'ENABLE_HARDENED_RUNTIME': 'YES',
    }))


def configurations(label, entries):
    return add(label, 'XCConfigurationList', buildConfigurations=entries,
               defaultConfigurationIsVisible=0, defaultConfigurationName='Release')


app = add('app', 'PBXFileReference', path='Array30RustTrial.app',
          sourceTree='BUILT_PRODUCTS_DIR', explicitFileType='wrapper.application', includeInIndex=0)
group = add('products', 'PBXGroup', name='Products', children=[app], sourceTree='<group>')
main = add('main', 'PBXGroup', children=refs + [group], sourceTree='<group>')
target = add('target', 'PBXNativeTarget', name='Array30RustTrial', productName='Array30RustTrial',
             productReference=app, productType='com.apple.product-type.application', buildPhases=phases,
             buildRules=[], dependencies=[], packageProductDependencies=products,
             buildConfigurationList=configurations('target-configs', target_configs))
project = add('project', 'PBXProject', attributes={'LastUpgradeCheck': '2700'},
              buildConfigurationList=configurations('project-configs', project_configs),
              compatibilityVersion='Xcode 14.0', developmentRegion='en', knownRegions=['en', 'Base', 'zh-Hant'],
              mainGroup=main, productRefGroup=group, packageReferences=packages,
              projectDirPath='', projectRoot='', targets=[target])


def serialize(value, level=0):
    pad = '\t' * level
    if isinstance(value, dict):
        return '{\n' + ''.join(pad + '\t' + json.dumps(str(k)) + ' = ' + serialize(v, level + 1) + ';\n'
                               for k, v in value.items()) + pad + '}'
    if isinstance(value, list):
        return '(\n' + ''.join(pad + '\t' + serialize(v, level + 1) + ',\n' for v in value) + pad + ')'
    return json.dumps(value, ensure_ascii=False)


out = ROOT / 'Array30RustTrial.xcodeproj'
out.mkdir(exist_ok=True)
(out / 'project.pbxproj').write_text('// !$*UTF8*$!\n' + serialize({
    'archiveVersion': 1, 'classes': {}, 'objectVersion': 56, 'objects': objects, 'rootObject': project,
}) + '\n')
print(f'Generated {out.name}: one application, {len(sources)} source files, four local modules.')
