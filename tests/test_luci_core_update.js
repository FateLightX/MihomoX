'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');

const source = fs.readFileSync(path.join(
    __dirname,
    '../luci-app-mihomox/htdocs/luci-static/resources/view/mihomox/app.js'
), 'utf8');
const iconPath = path.join(
    __dirname,
    '../luci-app-mihomox/htdocs/luci-static/resources/icons/mihomox.svg'
);
const rpcSource = fs.readFileSync(path.join(
    __dirname,
    '../luci-app-mihomox/root/usr/share/rpcd/ucode/luci.mihomox'
), 'utf8');

assert.ok(!rpcSource.includes('DETECTED_ARCH_CACHE'), 'core_status must not depend on a runtime cache file');
assert.ok(
    rpcSource.includes("metadata.architecture || state.architecture || detected || ''"),
    'installed architecture should fall back to the detected architecture'
);
assert.ok(source.includes("L.resource('icons/mihomox.svg')"), 'MihomoX title icon is missing');
assert.ok(source.includes("'class': 'mihomox-title-description'"), 'MihomoX description must be in the title row');
assert.ok(source.includes("new form.Map('mihomox', title)"), 'MihomoX description must not render below the title');
assert.ok(!source.includes('RLIMIT Config') && !source.includes('rlimit_'), 'procd RLIMIT options must not be exposed in LuCI');
assert.ok(!source.includes('env_go_max_procs') && !source.includes('env_go_mem_limit'), 'Go runtime environment limits must not be exposed in LuCI');
assert.ok(source.includes("s.taboption('general', form.Flag, 'fast_reload'"), 'procd general tab must remain in LuCI');
assert.ok(source.includes("s.taboption('environment_variable'"), 'procd environment variable tab must remain in LuCI');
assert.ok(fs.existsSync(iconPath), 'MihomoX SVG icon is missing');
const iconSource = fs.readFileSync(iconPath, 'utf8');
assert.ok(/<svg\b[^>]*viewBox="0 0 512 512"/.test(iconSource), 'MihomoX SVG viewBox is invalid');
assert.ok(/<path\b/.test(iconSource), 'MihomoX SVG must contain vector paths');
assert.ok(!/<image\b/.test(iconSource), 'MihomoX SVG must not embed the source PNG');

const formValues = {
    channel: 'Prerelease-Alpha',
    architecture: 'amd64-v3',
    mirror_prefix: 'https://mirror.example/',
    download_url: 'https://example.com/mihomo.gz',
    download_sha256: '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'
};
const nodes = {};
const pollCallbacks = [];
const timers = [];
const notifications = [];
const events = [];
let renderedMap;
let updateArgs;
let statusCallCount = 0;
let coreStatusCallCount = 0;
let applyArgs = [];
let applyError = null;
let applyUncheckedCalls = 0;
let indicatorCalls = [];

class FakeOption {
    constructor(name) {
        this.name = name;
    }

    value() { }
    depends() { }

    formvalue(sectionId) {
        assert.strictEqual(sectionId, 'core');
        return formValues[this.name];
    }

    getUIElement(sectionId) {
        assert.strictEqual(sectionId, 'core');
        return {
            setValue: (value) => {
                this.uiValue = value;
            }
        };
    }
}

class FakeSection {
    constructor(map) {
        this.map = map;
    }

    option(_, name) {
        const option = new FakeOption(name);
        this.map.options[name] = option;
        return option;
    }

    taboption(_, type, name) {
        return this.option(type, name);
    }

    tab() { }
}

class FakeMap {
    constructor() {
        this.options = {};
        renderedMap = this;
    }

    section() {
        return new FakeSection(this);
    }

    render() {
        return this;
    }
}

const form = {
    Map: FakeMap,
    TableSection: class { },
    NamedSection: class { },
    Value: class { },
    DummyValue: class { },
    Button: class { },
    ListValue: class { },
    Flag: class { },
    DynamicList: class { }
};
const view = { extend: (definition) => definition };
const uci = {
    load: () => Promise.resolve(),
    sections: () => [],
    apply: (...args) => {
        applyArgs.push(args);
        return applyError ? Promise.reject(applyError) : Promise.resolve(0);
    }
};
const poll = { add: (callback) => pollCallbacks.push(callback) };
const coreStatus = {
    installed_architecture: 'linux-amd64-v3',
    detected_architecture: 'linux-amd64-v3',
    updated_at: '2026-07-24 12:34:56'
};
let statusError = false;
let coreStatusError = false;
let updateCallCount = 0;
let resolveUpdate;
const mihomox = {
    inlineDescriptions: (node) => node,
    version: () => Promise.resolve({ app: '1.0', core: 'v1' }),
    status: () => {
        statusCallCount += 1;
        return statusError ? Promise.reject(new Error("unavailable")) : Promise.resolve(true);
    },
    coreStatus: () => {
        coreStatusCallCount += 1;
        return coreStatusError ? Promise.reject(new Error("unavailable")) : Promise.resolve(coreStatus);
    },
    listProfiles: () => Promise.resolve([]),
    updateCore: (...args) => {
        updateArgs = args;
        updateCallCount += 1;
        if (updateCallCount === 1) {
            return new Promise((resolve) => {
                resolveUpdate = () => resolve({
                    success: true,
                    started: true,
                    running: true,
                    channel: args[0]
                });
            });
        }
        if (updateCallCount === 3)
            throw new Error('rpc unavailable');
        return Promise.resolve({
            success: true,
            started: false,
            running: true,
            channel: args[0],
            message: 'update_already_running'
        });
    }
};
const E = (tag, attributes, children) => {
    const node = { tag, style: {}, value: '' };
    if (typeof attributes === 'string' || typeof attributes === 'number')
        node.children = [attributes];
    else if (attributes && typeof attributes === 'object')
        Object.assign(node, attributes);
    if (children !== undefined)
        node.children = children;
    return node;
};
String.prototype.format ||= function (...args) {
    let index = 0;
    return this.replace(/%[sd]/g, () => args[index++]);
};
const translate = (value) => value;
const L = {
    resolveDefault: (value) => value,
    resource: (path) => `/luci-static/resources/${path}`
};
const ui = {
    changes: {
        setIndicator: (value) => indicatorCalls.push(value),
        apply: (checked) => {
            assert.strictEqual(checked, false);
            applyUncheckedCalls += 1;
        }
    },
    addNotification: (title, message, type) => notifications.push({ title, message, type })
};
const window = {
    setTimeout: (callback, delay) => {
        timers.push({ callback, delay });
        return timers.length;
    }
};
class FakeCustomEvent {
    constructor(type) {
        this.type = type;
    }
}
const document = {
    getElementById: (id) => {
        nodes[id] ||= { style: {}, value: '', textContent: nodes[id]?.textContent || '', parentNode: { appendChild: () => {} } };
        return nodes[id];
    },
    querySelectorAll: () => {
        const btn = {
            textContent: 'Update Core',
            parentNode: {
                appendChild: (span) => {
                    nodes[span.id] = span;
                }
            }
        };
        return [btn];
    },
    dispatchEvent: (event) => events.push(event.type)
};

const loadView = new Function(
    'form', 'view', 'uci', 'poll', 'mihomox', 'E', '_', 'L', 'ui', 'window', 'CustomEvent', 'document',
    source
);
const appView = loadView(form, view, uci, poll, mihomox, E, translate, L, ui, window, FakeCustomEvent, document);

appView.render([null, []]);

assert.strictEqual(renderedMap.options.channel.default, 'Prerelease-Alpha');
assert.strictEqual(renderedMap.options._update_status, undefined);
const updateTime = renderedMap.options._update_time.cfgvalue();
assert.strictEqual(updateTime.value, '-');
assert.strictEqual(nodes.core_update_span, undefined);

const firstClick = renderedMap.options._update_core.onclick({ type: 'click' }, 'core');

Promise.resolve()
    .then(() => {
        assert.strictEqual(updateCallCount, 1);
        assert.ok(nodes.core_update_span);
        assert.strictEqual(nodes.core_update_span.textContent, 'Updating');
        // Concurrent second click while RPC in-flight.
        return renderedMap.options._update_core.onclick({ type: 'click' }, 'core');
    })
    .then(() => {
        assert.strictEqual(updateCallCount, 1);
        assert.strictEqual(nodes.core_update_span.textContent, 'Update request in progress');
        resolveUpdate();
        return firstClick;
    })
    .then(() => {
        assert.deepStrictEqual(updateArgs, [
            'Prerelease-Alpha',
            'amd64-v3',
            'https://mirror.example/',
            'https://example.com/mihomo.gz',
            '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'
        ]);
        assert.strictEqual(renderedMap.options.channel.uiValue, 'Prerelease-Alpha');
        assert.strictEqual(nodes.core_update_span.textContent, 'Updating');
        // After in-flight clears, another click should call backend again.
        return renderedMap.options._update_core.onclick({ type: 'click' }, 'core');
    })
    .then(() => {
        assert.strictEqual(updateCallCount, 2);
        assert.strictEqual(nodes.core_update_span.textContent, 'Update already running');
        // A synchronous RPC failure must not leave the LuCI button locked.
        return renderedMap.options._update_core.onclick({ type: 'click' }, 'core');
    })
    .then(() => {
        assert.strictEqual(updateCallCount, 3);
        assert.strictEqual(nodes.core_update_span.textContent, 'rpc unavailable');
        // The next click is accepted after the synchronous failure settles.
        return renderedMap.options._update_core.onclick({ type: 'click' }, 'core');
    })
    .then(async () => {
        assert.strictEqual(updateCallCount, 4);
        coreStatus.state = 'restart_failed';
        coreStatus.message = 'core installed but restart failed';
        await pollCallbacks[1]();
        assert.strictEqual(nodes.core_update_span.style.color, 'red');
        assert.strictEqual(nodes.core_update_span.textContent, coreStatus.message);
        statusError = true;
        coreStatusError = true;
        await pollCallbacks[0]();
        await pollCallbacks[1]();
        await pollCallbacks[0]();
        assert.strictEqual(nodes.core_status.value, 'Running (Read failed)');
        assert.strictEqual(nodes.core_update_time.value, coreStatus.updated_at + ' (Read failed)');
        assert.strictEqual(nodes.core_update_span.textContent, coreStatus.message, 'RPC failure preserves the last update status');
        statusError = false;
        coreStatusError = false;
        await pollCallbacks[0]();
        await pollCallbacks[1]();
        assert.strictEqual(nodes.core_status.value, 'Running');
        assert.strictEqual(nodes.core_update_time.value, coreStatus.updated_at);

        const statusCallsBeforeApply = statusCallCount;
        const coreStatusCallsBeforeApply = coreStatusCallCount;
        appView.handleSave = () => Promise.resolve();
        await appView.handleSaveApply(null, '0');
        assert.deepStrictEqual(applyArgs, [[30]]);
        assert.deepStrictEqual(indicatorCalls, [0]);
        assert.deepStrictEqual(events, ['uci-applied']);
        assert.strictEqual(notifications.length, 1);
        assert.strictEqual(notifications[0].type, 'info');
        assert.strictEqual(notifications[0].message.children[0], 'Configuration changes applied.');
        assert.deepStrictEqual(timers.map((timer) => timer.delay), [1500, 4000]);
        timers[0].callback();
        timers[1].callback();
        await Promise.resolve();
        assert.strictEqual(statusCallCount, statusCallsBeforeApply + 2);
        assert.strictEqual(coreStatusCallCount, coreStatusCallsBeforeApply + 2);

        timers.length = 0;
        applyArgs = [];
        await appView.handleSaveApply(null, '1');
        assert.strictEqual(applyUncheckedCalls, 1);
        assert.deepStrictEqual(applyArgs, []);
        assert.strictEqual(timers.length, 0);

        timers.length = 0;
        notifications.length = 0;
        applyError = new Error('apply failed');
        await appView.handleSaveApply(null, '0');
        assert.strictEqual(notifications.length, 1);
        assert.strictEqual(notifications[0].type, 'danger');
        assert.strictEqual(notifications[0].message.children[0], 'Failed to apply configuration changes: apply failed');
        assert.strictEqual(timers.length, 0);
        console.log('LuCI core update tests passed');
    })
    .catch((error) => {
        console.error(error);
        process.exitCode = 1;
    });
