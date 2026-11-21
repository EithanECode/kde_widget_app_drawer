#pragma once

#include <QAbstractListModel>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QIcon>
#include <QImage>
#include <QList>
#include <QString>
#include <QtQml/qqmlregistration.h>

struct StatusNotifierAppItem {
    QString service;
    QString path;
    QString id;
    QString title;
    QString category;
    QString status;
    QString iconName;
    QIcon icon;
    bool itemIsMenu = false;
};

class SNIModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT

public:
    enum Roles {
        IdRole = Qt::UserRole + 1,
        TitleRole,
        CategoryRole,
        StatusRole,
        IconNameRole,
        IconRole,
        SourceRole,
        ItemIsMenuRole
    };
    Q_ENUM(Roles)

    explicit SNIModel(QObject *parent = nullptr);
    ~SNIModel() override;

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE void activate(int row, int x, int y);
    Q_INVOKABLE void contextMenu(int row, int x, int y);
    Q_INVOKABLE void secondaryActivate(int row, int x, int y);
    Q_INVOKABLE void refresh();

public Q_SLOTS:
    void onItemRegistered(const QString &serviceAndPath);
    void onItemUnregistered(const QString &serviceAndPath);

private:
    void setupWatcher();
    void queryRegisteredItems();
    void fetchItemProperties(int index);
    static void parseServiceAndPath(const QString &raw, QString &service, QString &path);

    QList<StatusNotifierAppItem> m_items;
    QDBusInterface *m_watcherInterface = nullptr;
};

