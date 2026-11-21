#pragma once

#include <QQmlEngineExtensionPlugin>

class SNIPlugin : public QQmlEngineExtensionPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlEngineExtensionInterface_iid)
public:
    SNIPlugin(QObject *parent = nullptr) : QQmlEngineExtensionPlugin(parent) {}
};

