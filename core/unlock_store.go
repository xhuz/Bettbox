package main

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"sync"
	"time"

	"github.com/metacubex/bbolt"
	"github.com/metacubex/mihomo/log"
)

type unlockResult struct {
	Status    string `json:"status"`
	Region    string `json:"region,omitempty"`
	Latency   *int   `json:"latency,omitempty"`
	Colo      string `json:"colo,omitempty"`
	IP        string `json:"ip,omitempty"`
	IsWarp    bool   `json:"isWarp,omitempty"`
	CheckedAt int64  `json:"checkedAt,omitempty"`
}

type unlockResults map[string]map[string]unlockResult

type unlockRequest struct {
	Op      string        `json:"op"`
	Profile string        `json:"profile"`
	Entries unlockResults `json:"entries"`
}

type unlockDatabase struct {
	mu   sync.Mutex
	path string
	db   *bbolt.DB
}

var unlockStore unlockDatabase

func (s *unlockDatabase) init(home string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.db != nil {
		if err := s.db.Close(); err != nil {
			log.Warnln("[UnlockStore] close: %v", err)
		}
		s.db = nil
	}
	s.path = ""
	if home != "" {
		s.path = filepath.Join(home, "unlock.db")
	}
}

func (s *unlockDatabase) run(req unlockRequest) (unlockResults, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.path == "" || req.Profile == "" {
		return nil, errors.New("unlock store missing home or profile")
	}
	if s.db == nil {
		if info, err := os.Lstat(s.path); err == nil && !info.Mode().IsRegular() {
			return nil, errors.New("invalid unlock database path")
		} else if err != nil && !os.IsNotExist(err) {
			return nil, err
		}
		db, err := bbolt.Open(s.path, 0o600, &bbolt.Options{Timeout: time.Second})
		if err != nil {
			return nil, err
		}
		s.db = db
	}
	profile := []byte("profile:" + req.Profile)
	out := unlockResults{}
	switch req.Op {
	case "delete":
		return out, s.db.Update(func(tx *bbolt.Tx) error {
			if tx.Bucket(profile) == nil {
				return nil
			}
			return tx.DeleteBucket(profile)
		})
	case "write":
		if len(req.Entries) == 0 {
			return out, nil
		}
		return out, s.db.Update(func(tx *bbolt.Tx) error {
			b, err := tx.CreateBucketIfNotExists(profile)
			if err != nil {
				return err
			}
			for name, platforms := range req.Entries {
				node, err := b.CreateBucketIfNotExists([]byte(name))
				if err != nil {
					return err
				}
				for platform, result := range platforms {
					key := []byte(platform)
					if result.Status == "" {
						return errors.New("missing unlock status")
					}
					if result.CheckedAt == 0 {
						result.CheckedAt = time.Now().Unix()
					}
					data, err := json.Marshal(result)
					if err != nil {
						return err
					}
					if err = node.Put(key, data); err != nil {
						return err
					}
				}
			}
			return nil
		})
	case "load":
	default:
		return nil, errors.New("unknown unlock operation")
	}
	err := s.db.View(func(tx *bbolt.Tx) error {
		b := tx.Bucket(profile)
		if b == nil {
			return nil
		}
		return b.ForEach(func(name, _ []byte) error {
			node := b.Bucket(name)
			if node == nil {
				return errors.New("invalid unlock node")
			}
			platforms := map[string]unlockResult{}
			out[string(name)] = platforms
			return node.ForEach(func(key, value []byte) error {
				var result unlockResult
				if err := json.Unmarshal(value, &result); err != nil {
					return err
				}
				platforms[string(key)] = result
				return nil
			})
		})
	})
	return out, err
}

func handleUnlockStore(data string) string {
	var req unlockRequest
	if err := json.Unmarshal([]byte(data), &req); err != nil {
		return ""
	}
	entries, err := unlockStore.run(req)
	if err != nil {
		log.Warnln("[UnlockStore] %s failed: %v", req.Op, err)
		return ""
	}
	body, err := json.Marshal(entries)
	if err != nil {
		return ""
	}
	return string(body)
}
