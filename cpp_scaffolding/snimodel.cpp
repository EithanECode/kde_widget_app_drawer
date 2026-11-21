#include "snimodel.h"

#include <QDBusArgument>
#include <QDBusMessage>
#include <QDBusReply>
#include <QDebug>
#include <qendian.h>
#include <QImage>
#include <QPixmap>

SNIModel::SNIModel(QObject *parent)
    : QAbstractListModel(parent)
{
    setupWatcher();
    queryRegisteredItems();
}

SNIModel::~SNIModel()
{
    delete m_watcherInterface;
}

int SNIModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid()) {
        return 0;
    }
    return m_items.size();
}

QVariant SNIModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_items.size()) {
        return QVariant();
    }

    const StatusNotifierAppItem &item = m_items.at(index.row());

    switch (role) {
    case Qt::DisplayRole:
    case TitleRole:
        return item.title.isEmpty() ? item.id : item.title;
    case IdRole:
        return item.id;
    case CategoryRole:
        return item.category;
    case StatusRole:
        return item.status;
    case IconNameRole:
        return item.iconName;
    case IconRole:
        return item.icon;
    case SourceRole:
        return item.service + item.path;
    case ItemIsMenuRole:
        return item.itemIsMenu;
    default:
        return QVariant();
    }
}

QHash<int, QByteArray> SNIModel::roleNames() const
{
    QHash<int, QByteArray> roles;
    roles[IdRole] = "Id";
    roles[TitleRole] = "Title";
    roles[CategoryRole] = "Category";
    roles[StatusRole] = "Status";
    roles[IconNameRole] = "IconName";
    roles[IconRole] = "Icon";
    roles[SourceRole] = "DataEngineSource";
    roles[ItemIsMenuRole] = "ItemIsMenu";
    return roles;
}

void SNIModel::parseServiceAndPath(const QString &raw, QString &service, QString &path)
{
    int slash = raw.indexOf('/');
    if (slash != -1) {
        service = raw.left(slash);
        path = raw.mid(slash);
    } else {
        service = raw;
        path = QStringLiteral("/StatusNotifierItem");
    }
}

void SNIModel::setupWatcher()
{
    m_watcherInterface = new QDBusInterface(
        QStringLiteral("org.kde.StatusNotifierWatcher"),
        QStringLiteral("/StatusNotifierWatcher"),
        QStringLiteral("org.kde.StatusNotifierWatcher"),
        QDBusConnection::sessionBus(),
        this
    );

    QDBusConnection::sessionBus().connect(
        QStringLiteral("org.kde.StatusNotifierWatcher"),
        QStringLiteral("/StatusNotifierWatcher"),
        QStringLiteral("org.kde.StatusNotifierWatcher"),
        QStringLiteral("StatusNotifierItemRegistered"),
        this,
        SLOT(onItemRegistered(QString))
    );

    QDBusConnection::sessionBus().connect(
        QStringLiteral("org.kde.StatusNotifierWatcher"),
        QStringLiteral("/StatusNotifierWatcher"),
        QStringLiteral("org.kde.StatusNotifierWatcher"),
        QStringLiteral("StatusNotifierItemUnregistered"),
        this,
        SLOT(onItemUnregistered(QString))
    );
}

void SNIModel::queryRegisteredItems()
{
    if (!m_watcherInterface || !m_watcherInterface->isValid()) {
        return;
    }

    QDBusReply<QStringList> reply = m_watcherInterface->call(QStringLiteral("Get"),
                                                             QStringLiteral("org.kde.StatusNotifierWatcher"),
                                                             QStringLiteral("RegisteredStatusNotifierItems"));
    if (!reply.isValid()) {
        // Fallback vía propiedad directa
        QVariant prop = m_watcherInterface->property("RegisteredStatusNotifierItems");
        if (prop.isValid()) {
            const QStringList list = prop.toStringList();
            for (const QString &itemStr : list) {
                onItemRegistered(itemStr);
            }
        }
        return;
    }

    for (const QString &itemStr : reply.value()) {
        onItemRegistered(itemStr);
    }
}

void SNIModel::onItemRegistered(const QString &serviceAndPath)
{
    QString service, path;
    parseServiceAndPath(serviceAndPath, service, path);

    for (const auto &item : m_items) {
        if (item.service == service && item.path == path) {
            return; // Ya registrado
        }
    }

    StatusNotifierAppItem newItem;
    newItem.service = service;
    newItem.path = path;

    int newIndex = m_items.size();
    beginInsertRows(QModelIndex(), newIndex, newIndex);
    m_items.append(newItem);
    endInsertRows();

    fetchItemProperties(newIndex);
}

void SNIModel::onItemUnregistered(const QString &serviceAndPath)
{
    QString service, path;
    parseServiceAndPath(serviceAndPath, service, path);

    for (int i = 0; i < m_items.size(); ++i) {
        if (m_items[i].service == service && m_items[i].path == path) {
            beginRemoveRows(QModelIndex(), i, i);
            m_items.removeAt(i);
            endRemoveRows();
            return;
        }
    }
}

void SNIModel::fetchItemProperties(int index)
{
    if (index < 0 || index >= m_items.size()) {
        return;
    }

    StatusNotifierAppItem &item = m_items[index];
    QDBusInterface iface(item.service, item.path, QStringLiteral("org.kde.StatusNotifierItem"), QDBusConnection::sessionBus());

    if (!iface.isValid()) {
        return;
    }

    item.id = iface.property("Id").toString();
    item.title = iface.property("Title").toString();
    item.category = iface.property("Category").toString();
    item.status = iface.property("Status").toString();
    item.iconName = iface.property("IconName").toString();
    item.itemIsMenu = iface.property("ItemIsMenu").toBool();

    if (!item.iconName.isEmpty()) {
        item.icon = QIcon::fromTheme(item.iconName);
    }

    // Deserializar IconPixmap si no hay icono por nombre de tema
    if (item.icon.isNull()) {
        QVariant pixmapVar = iface.property("IconPixmap");
        if (pixmapVar.canConvert<QDBusArgument>()) {
            const QDBusArgument arg = pixmapVar.value<QDBusArgument>();
            if (arg.currentType() == QDBusArgument::ArrayType) {
                QDBusArgument arrayArg = arg;
                arrayArg.beginArray();
                while (!arrayArg.atEnd()) {
                    arrayArg.beginStructure();
                    int width = 0;
                    int height = 0;
                    QByteArray bytes;
                    arrayArg >> width >> height >> bytes;
                    arrayArg.endStructure();

                    if (width > 0 && height > 0 && bytes.size() >= width * height * 4) {
                        // Los datos vienen en orden de red ARGB32 (big endian)
                        QImage img(width, height, QImage::Format_ARGB32);
                        const quint32 *src = reinterpret_cast<const quint32*>(bytes.constData());
                        for (int y = 0; y < height; ++y) {
                            quint32 *dest = reinterpret_cast<quint32*>(img.scanLine(y));
                            for (int x = 0; x < width; ++x) {
                                dest[x] = qFromBigEndian(src[y * width + x]);
                            }
                        }
                        item.icon.addPixmap(QPixmap::fromImage(img));
                    }
                }
                arrayArg.endArray();
            }
        }
    }

    if (item.icon.isNull()) {
        item.icon = QIcon::fromTheme(QStringLiteral("application-x-executable"));
    }

    QModelIndex modelIdx = createIndex(index, 0);
    Q_EMIT dataChanged(modelIdx, modelIdx);
}

void SNIModel::activate(int row, int x, int y)
{
    if (row < 0 || row >= m_items.size()) {
        return;
    }
    const auto &item = m_items.at(row);
    QDBusInterface iface(item.service, item.path, QStringLiteral("org.kde.StatusNotifierItem"), QDBusConnection::sessionBus());
    iface.asyncCall(QStringLiteral("Activate"), x, y);
}

void SNIModel::contextMenu(int row, int x, int y)
{
    if (row < 0 || row >= m_items.size()) {
        return;
    }
    const auto &item = m_items.at(row);
    QDBusInterface iface(item.service, item.path, QStringLiteral("org.kde.StatusNotifierItem"), QDBusConnection::sessionBus());
    iface.asyncCall(QStringLiteral("ContextMenu"), x, y);
}

void SNIModel::secondaryActivate(int row, int x, int y)
{
    if (row < 0 || row >= m_items.size()) {
        return;
    }
    const auto &item = m_items.at(row);
    QDBusInterface iface(item.service, item.path, QStringLiteral("org.kde.StatusNotifierItem"), QDBusConnection::sessionBus());
    iface.asyncCall(QStringLiteral("SecondaryActivate"), x, y);
}

void SNIModel::refresh()
{
    beginResetModel();
    m_items.clear();
    endResetModel();
    queryRegisteredItems();
}
