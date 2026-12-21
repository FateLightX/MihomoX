'use strict';
'require form';
'require view';
'require uci';
'require fs';
'require tools.mihomox as mihomox';

const STORAGE_KEY = 'mihomox.editor.file';

function filterEditableFiles(files) {
    return (files || []).filter(function (file) {
        return isEditablePath(file ? file.name : '');
    });
}

function isEditablePath(path) {
    return !/\.mrs$/i.test(String(path || ''));
}

function addEditableFileOption(option, path, label, name) {
    if (isEditablePath(name || path))
        option.value(path, label);
}

function readStoredFile() {
    try {
        return window.localStorage.getItem(STORAGE_KEY) || '';
    } catch (e) {
        return '';
    }
}

function storeFile(path) {
    try {
        window.localStorage.setItem(STORAGE_KEY, path);
    } catch (e) {
        /* localStorage is optional */
    }
}

return view.extend({
    load: function () {
        return Promise.all([
            uci.load('mihomox'),
            mihomox.listProfiles().then(filterEditableFiles),
            mihomox.listRuleProviders().then(filterEditableFiles),
            mihomox.listProxyProviders().then(filterEditableFiles)
        ]);
    },
    render: function (data) {
        const subscriptions = uci.sections('mihomox', 'subscription');
        const profiles = data[1];
        const ruleProviders = data[2];
        const proxyProviders = data[3];

        let m, s, o;

        m = new form.Map('mihomox');
        s = m.section(form.NamedSection, 'editor', 'editor', _('Editor'));

        o = s.option(form.ListValue, '_file', _('Choose File'));
        o.optional = false;

        for (const profile of profiles)
            addEditableFileOption(o, mihomox.profilesDir + '/' + profile.name, _('File:') + profile.name, profile.name);

        for (const subscription of subscriptions)
            o.value(mihomox.subscriptionsDir + '/' + subscription['.name'] + '.yaml', _('Subscription:') + subscription.name);

        for (const ruleProvider of ruleProviders)
            addEditableFileOption(o, mihomox.ruleProvidersDir + '/' + ruleProvider.name, _('Rule Provider:') + ruleProvider.name, ruleProvider.name);

        for (const proxyProvider of proxyProviders)
            addEditableFileOption(o, mihomox.proxyProvidersDir + '/' + proxyProvider.name, _('Proxy Provider:') + proxyProvider.name, proxyProvider.name);

        o.value(mihomox.mixinFilePath, _('File for Mixin'));
        // The startup profile is generated from the selected source profile and mixin.
        o.write = function () { return true; };

        const fileOption = o;
        const filePaths = fileOption.keylist || [];
        const storedFile = readStoredFile();
        fileOption.default = filePaths.includes(storedFile) ? storedFile : filePaths[0];

        fileOption.onchange = function (event, section_id, value) {
            if (!value || !isEditablePath(value))
                return;
            fileOption.default = value;
            storeFile(value);
            return L.resolveDefault(fs.read_direct(value), '').then(function (content) {
                var uiElement = m.lookupOption('_file_content', section_id)?.[0]?.getUIElement(section_id);
                if (uiElement)
                    uiElement.setValue(content);
            });
        };

        o = s.option(form.TextValue, '_file_content');
        o.rows = 25;
        o.wrap = false;
        o.write = function (section_id, formvalue) {
            const path = m.lookupOption('_file', section_id)?.[0]?.formvalue(section_id);
            if (!path || !isEditablePath(path))
                return;
            return mihomox.writefile(path, formvalue);
        };
        o.remove = function (section_id) {
            const path = m.lookupOption('_file', section_id)?.[0]?.formvalue(section_id);
            if (!path || !isEditablePath(path))
                return;
            return mihomox.writefile(path);
        };

        this._editorMap = m;

        return Promise.resolve(m.render()).then(function (node) {
            return this._reloadEditorContent().then(function () {
                return node;
            });
        }.bind(this));
    },
    _reloadEditorContent: function () {
        const m = this._editorMap;
        if (!m)
            return Promise.resolve();

        const selected = m.lookupOption('_file', 'editor');
        const path = selected && selected[0] ? selected[0].formvalue('editor') : '';
        if (!path || !isEditablePath(path))
            return Promise.resolve();

        return L.resolveDefault(fs.read_direct(path), '').then(function (content) {
            const contentOption = m.lookupOption('_file_content', 'editor');
            const uiElement = contentOption && contentOption[0] ? contentOption[0].getUIElement('editor') : null;
            if (uiElement)
                uiElement.setValue(content);
        });
    },
    handleSave: function (ev) {
        const m = this._editorMap;
        if (!m)
            return Promise.resolve();
        return m.save().then(this._reloadEditorContent.bind(this));
    },
    handleSaveApply: function (ev, mode) {
        return this.handleSave(ev).then(function () {
            return mode === '0' ? mihomox.reload() : mihomox.restart();
        });
    },
    handleReset: null
});
