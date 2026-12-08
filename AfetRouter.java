package routing;

import java.util.Collection;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

import core.DTNHost;
import core.Message;
import core.ModuleCommunicationBus;
import core.NetworkInterface;
import core.Settings;
import core.SimClock;
import routing.util.EnergyModel;
import util.Tuple;

/**
 * AfetRouter v1.3: Spray and Wait + mesaj onceligi (SOS > OK > GEN)
 * + pile gore adaptif tarama (esik tabanli v1.2 veya hedef omre gore v1.3).
 */
public class AfetRouter extends SprayAndWaitRouter {

    public static final String AFET_NS = "AfetRouter";
    private static final double[] LEVELS = {1.0, 2.0, 5.0, 10.0, 20.0};

    private boolean sendPriority = true;
    private boolean dropPriority = true;
    private boolean adaptiveScan = false;
    private double scanMid = 5.0;
    private double scanLow = 10.0;
    private double battMid = 0.5;
    private double battLow = 0.2;

    private int copiesSos = -1;
    private int copiesOk = -1;
    private int copiesGen = -1;

    private boolean pacing = false;
    private double targetLife = 43200;
    private double checkEvery = 600;

    private double maxEnergy = -1;
    private double baseInterval = 0.0;
    private double curInterval = -1;

    private int levelIdx = -1;
    private double lastCheckTime = -1;
    private double lastCheckEnergy = -1;

    public AfetRouter(Settings s) {
        super(s);
        Settings a = new Settings(AFET_NS);
        if (a.contains("sendPriority")) sendPriority = a.getBoolean("sendPriority");
        if (a.contains("dropPriority")) dropPriority = a.getBoolean("dropPriority");
        if (a.contains("adaptiveScan")) adaptiveScan = a.getBoolean("adaptiveScan");
        if (a.contains("scanIntervalMid")) scanMid = a.getDouble("scanIntervalMid");
        if (a.contains("scanIntervalLow")) scanLow = a.getDouble("scanIntervalLow");
        if (a.contains("battMid")) battMid = a.getDouble("battMid");
        if (a.contains("battLow")) battLow = a.getDouble("battLow");
        if (a.contains("copiesSos")) copiesSos = a.getInt("copiesSos");
        if (a.contains("copiesOk")) copiesOk = a.getInt("copiesOk");
        if (a.contains("copiesGen")) copiesGen = a.getInt("copiesGen");
        if (a.contains("pacing")) pacing = a.getBoolean("pacing");
        if (a.contains("targetLifetime")) targetLife = a.getDouble("targetLifetime");
        if (a.contains("checkEvery")) checkEvery = a.getDouble("checkEvery");
    }

    protected AfetRouter(AfetRouter r) {
        super(r);
        this.sendPriority = r.sendPriority;
        this.dropPriority = r.dropPriority;
        this.adaptiveScan = r.adaptiveScan;
        this.scanMid = r.scanMid;
        this.scanLow = r.scanLow;
        this.battMid = r.battMid;
        this.battLow = r.battLow;
        this.copiesSos = r.copiesSos;
        this.copiesOk = r.copiesOk;
        this.copiesGen = r.copiesGen;
        this.pacing = r.pacing;
        this.targetLife = r.targetLife;
        this.checkEvery = r.checkEvery;
    }

    /** 0 = en yuksek oncelik. Oncelik mesaj kimligindeki turden okunur. */
    protected int priorityOf(Message m) {
        String id = m.getId();
        if (id.startsWith("SOS")) return 0;
        if (id.startsWith("OK")) return 1;
        return 2;
    }

    /** Liste elemani ya Message ya da Tuple(Message, Connection) olabilir. */
    private Message toMessage(Object o) {
        if (o instanceof Tuple) {
            return (Message) ((Tuple) o).getKey();
        }
        return (Message) o;
    }

    @Override
    @SuppressWarnings({"unchecked", "rawtypes"})
    protected List sortByQueueMode(List list) {
        List sorted = super.sortByQueueMode(list);
        if (!sendPriority) {
            return sorted;
        }
        Collections.sort(sorted, new Comparator() {
            public int compare(Object x, Object y) {
                return priorityOf(toMessage(x)) - priorityOf(toMessage(y));
            }
        });
        return sorted;
    }

    @Override
    protected Message getNextMessageToRemove(boolean excludeMsgBeingSent) {
        if (!dropPriority) {
            return super.getNextMessageToRemove(excludeMsgBeingSent);
        }
        Collection<Message> messages = this.getMessageCollection();
        Message victim = null;
        for (Message m : messages) {
            if (excludeMsgBeingSent && isSending(m.getId())) {
                continue;
            }
            if (victim == null) {
                victim = m;
                continue;
            }
            int pm = priorityOf(m);
            int pv = priorityOf(victim);
            if (pm > pv || (pm == pv && m.getReceiveTime() < victim.getReceiveTime())) {
                victim = m;
            }
        }
        return victim;
    }

    /** v1.2: pil yuzdesine gore kademeli tarama araligi. */
    private void adaptScanInterval() {
        DTNHost host = getHost();
        if (host == null) return;
        ModuleCommunicationBus bus = host.getComBus();
        if (!bus.containsProperty(EnergyModel.ENERGY_VALUE_ID)
                || !bus.containsProperty(NetworkInterface.SCAN_INTERVAL_ID)) {
            return;
        }
        double e = bus.getDouble(EnergyModel.ENERGY_VALUE_ID, -1);
        if (e < 0) return;
        if (e > maxEnergy) maxEnergy = e;
        if (curInterval < 0) {
            baseInterval = bus.getDouble(NetworkInterface.SCAN_INTERVAL_ID, 0.0);
            curInterval = baseInterval;
        }
        double frac = (maxEnergy > 0) ? e / maxEnergy : 1.0;
        double target = baseInterval;
        if (frac < battLow) {
            target = Math.max(baseInterval, scanLow);
        } else if (frac < battMid) {
            target = Math.max(baseInterval, scanMid);
        }
        if (target != curInterval) {
            bus.updateProperty(NetworkInterface.SCAN_INTERVAL_ID, Double.valueOf(target));
            curInterval = target;
        }
    }

    /** v1.3: pil hedef omur boyunca yetecek sekilde tarama araligini ayarlar. */
    private void paceScanInterval() {
        DTNHost host = getHost();
        if (host == null) return;
        ModuleCommunicationBus bus = host.getComBus();
        if (!bus.containsProperty(EnergyModel.ENERGY_VALUE_ID)
                || !bus.containsProperty(NetworkInterface.SCAN_INTERVAL_ID)) {
            return;
        }
        double e = bus.getDouble(EnergyModel.ENERGY_VALUE_ID, -1);
        if (e < 0) return;
        double now = SimClock.getTime();

        if (levelIdx < 0) {
            double cur = bus.getDouble(NetworkInterface.SCAN_INTERVAL_ID, 0.0);
            levelIdx = 0;
            for (int i = 0; i < LEVELS.length; i++) {
                if (LEVELS[i] <= cur) levelIdx = i;
            }
            if (cur != LEVELS[levelIdx]) {
                bus.updateProperty(NetworkInterface.SCAN_INTERVAL_ID, Double.valueOf(LEVELS[levelIdx]));
            }
            lastCheckTime = now;
            lastCheckEnergy = e;
            return;
        }
        if (now - lastCheckTime < checkEvery) return;

        double rate = (lastCheckEnergy - e) / (now - lastCheckTime);
        double remaining = targetLife - now;
        lastCheckTime = now;
        lastCheckEnergy = e;
        if (remaining <= 0) return;

        int newIdx = levelIdx;
        if (e <= 0) {
            newIdx = LEVELS.length - 1;
        } else if (rate > 0) {
            double projected = e / rate;
            if (projected < remaining * 0.9) {
                newIdx = Math.min(levelIdx + 1, LEVELS.length - 1);
            } else if (projected > remaining * 1.5) {
                newIdx = Math.max(levelIdx - 1, 0);
            }
        } else {
            newIdx = Math.max(levelIdx - 1, 0);
        }
        if (newIdx != levelIdx) {
            levelIdx = newIdx;
            bus.updateProperty(NetworkInterface.SCAN_INTERVAL_ID, Double.valueOf(LEVELS[levelIdx]));
        }
    }

    @Override
    public boolean createNewMessage(Message msg) {
        boolean ok = super.createNewMessage(msg);
        int pr = priorityOf(msg);
        int c = copiesGen;
        if (pr == 0) c = copiesSos;
        else if (pr == 1) c = copiesOk;
        if (c > 0) {
            msg.updateProperty(MSG_COUNT_PROPERTY, Integer.valueOf(c));
        }
        return ok;
    }

    @Override
    public void update() {
        super.update();
        if (pacing) {
            paceScanInterval();
        } else if (adaptiveScan) {
            adaptScanInterval();
        }
    }

    @Override
    public AfetRouter replicate() {
        return new AfetRouter(this);
    }
}
